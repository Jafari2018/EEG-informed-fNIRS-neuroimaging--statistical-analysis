%% ============================================================
% AIM 2 - Pairwise Cohen's dz and Hedges' gz
%
% Input:
%   Individual participant/task beta coefficient CSV files
%   e.g. 023_TAP_beta_values_uM.csv
%
% Folder:
%   /Users/behnazj/Desktop/Levan/Data/BetaValues
%
% Output:
%   /Users/behnazj/Desktop/Levan/Data/Aim2
%
% Pairwise comparisons:
%   REST vs TAP
%   REST vs TWOBACK
%   REST vs PASAT
%   TAP vs TWOBACK
%   TAP vs PASAT
%   TWOBACK vs PASAT
%
% Difference convention:
%   Task2 - Task1
%
% Effect sizes:
%   Cohen's dz = mean paired difference / SD paired difference
%   Hedges' gz = small-sample corrected Cohen's dz
%
% Effect-size interpretation:
%   Trivial  : |g| < 0.20
%   Small    : 0.20 <= |g| < 0.50
%   Moderate : 0.50 <= |g| < 0.80
%   Large    : |g| >= 0.80
%% ============================================================

clear;
clc;

%% ------------------------------------------------------------
% Paths
%% ------------------------------------------------------------

betaFolder = ...
    '/Users/behnazj/Desktop/Levan/Data/BetaValues';

outputFolder = ...
    '/Users/behnazj/Desktop/Levan/Data/Aim2';

if ~exist(outputFolder,'dir')
    mkdir(outputFolder);
end


%% ------------------------------------------------------------
% Read all participant/task beta files
%% ------------------------------------------------------------

files = dir(fullfile(betaFolder,...
    '*_beta_values_uM.csv'));

fprintf('Number of beta files found: %d\n',length(files));

if isempty(files)
    error('No *_beta_values_uM.csv files were found.');
end

AllBeta = table();

for i = 1:length(files)

    filename = fullfile(betaFolder,files(i).name);

    fprintf('Reading: %s\n',files(i).name);

    T = readtable(filename);

    % Check required variables
    requiredVars = {...
        'SubjectID',...
        'Task',...
        'Regressor',...
        'HbType',...
        'Channel',...
        'Beta_uM'};

    missingVars = setdiff(requiredVars,T.Properties.VariableNames);

    if ~isempty(missingVars)
        error(...
            'File %s is missing variables: %s',...
            files(i).name,...
            strjoin(missingVars,', '));
    end

    % Standardize variable types
    T.SubjectID = string(T.SubjectID);
    T.Task      = string(T.Task);
    T.Regressor = string(T.Regressor);
    T.HbType    = string(T.HbType);

    T.Channel = double(T.Channel);
    T.Beta_uM = double(T.Beta_uM);

    AllBeta = [AllBeta; T];

end

fprintf('\nTotal beta rows loaded: %d\n',height(AllBeta));


%% ------------------------------------------------------------
% Keep only HbO and HbR
%% ------------------------------------------------------------

AllBeta = AllBeta(...
    ismember(AllBeta.HbType,["HbO","HbR"]),:);

fprintf('Rows after keeping HbO/HbR: %d\n',...
    height(AllBeta));


%% ------------------------------------------------------------
% Remove missing / non-finite beta values
%% ------------------------------------------------------------

AllBeta = AllBeta(...
    isfinite(AllBeta.Beta_uM),:);


%% ------------------------------------------------------------
% Keep only long-separation channels
%
% Same definition used in Aim 2:
% Long channel = Detector <= 16
%% ------------------------------------------------------------

probeFile = ...
    '/Users/behnazj/Desktop/Levan/Data/Standard_probeInfo.mat';

load(probeFile,'probeInfo');

ChannelIndex = probeInfo.probes.index_c;

Source   = ChannelIndex(:,1);
Detector = ChannelIndex(:,2);

LongChannels = find(Detector <= 16);

AllBeta = AllBeta(...
    ismember(AllBeta.Channel,LongChannels),:);

fprintf('Long-separation channels retained: %d\n',...
    length(LongChannels));

fprintf('Rows after LS-channel filtering: %d\n',...
    height(AllBeta));


%% ------------------------------------------------------------
% Check for duplicate participant/task/band/Hb/channel entries
%% ------------------------------------------------------------

keyTable = AllBeta(:,{...
    'SubjectID',...
    'Task',...
    'Regressor',...
    'HbType',...
    'Channel'});

Gdup = findgroups(keyTable);

dupCounts = splitapply(@numel,...
    AllBeta.Beta_uM,Gdup);


if any(dupCounts > 1)

    warning(['Duplicate participant/task/band/Hb/channel ',...
        'entries were found. Please inspect the input files.']);

end


%% ------------------------------------------------------------
% Task pairs
%
% IMPORTANT:
% Difference = Task2 - Task1
%% ------------------------------------------------------------

taskPairs = {...
    'REST',     'TAP';...
    'REST',     'TWOBACK';...
    'REST',     'PASAT';...
    'TAP',      'TWOBACK';...
    'TAP',      'PASAT';...
    'TWOBACK',  'PASAT'};


%% ------------------------------------------------------------
% Unique analysis dimensions
%% ------------------------------------------------------------

bands = unique(AllBeta.Regressor,'stable');
hbTypes = ["HbO","HbR"];

PairwiseEffectSizes = table();


%% ============================================================
% Calculate pairwise effects
%% ============================================================

for b = 1:length(bands)

    currentBand = bands(b);

    for h = 1:length(hbTypes)

        currentHb = hbTypes(h);

        for c = 1:length(LongChannels)

            currentCh = LongChannels(c);

            % --------------------------------------------
            % Select one band x Hb x channel
            % --------------------------------------------

            Tmodel = AllBeta(...
                AllBeta.Regressor == currentBand & ...
                AllBeta.HbType == currentHb & ...
                AllBeta.Channel == currentCh,...
                :);

            if isempty(Tmodel)
                continue
            end

            % Source / detector
            currentSource = Source(currentCh);
            currentDetector = Detector(currentCh);


            %% --------------------------------------------
            % Six task comparisons
            %% --------------------------------------------

            for p = 1:size(taskPairs,1)

                task1 = string(taskPairs{p,1});
                task2 = string(taskPairs{p,2});

                T1 = Tmodel(Tmodel.Task == task1,:);
                T2 = Tmodel(Tmodel.Task == task2,:);

                if isempty(T1) || isempty(T2)
                    continue
                end


                %% ----------------------------------------
                % Pair participants
                %% ----------------------------------------

                subjects1 = string(T1.SubjectID);
                subjects2 = string(T2.SubjectID);

                pairedSubjects = intersect(...
                    subjects1,...
                    subjects2,...
                    'stable');

                N_Paired = length(pairedSubjects);

                if N_Paired < 2
                    continue
                end


                %% ----------------------------------------
                % Extract paired beta coefficients
                %% ----------------------------------------

                beta1 = nan(N_Paired,1);
                beta2 = nan(N_Paired,1);

                for s = 1:N_Paired

                    subj = pairedSubjects(s);

                    idx1 = find(...
                        T1.SubjectID == subj,...
                        1);

                    idx2 = find(...
                        T2.SubjectID == subj,...
                        1);

                    beta1(s) = T1.Beta_uM(idx1);
                    beta2(s) = T2.Beta_uM(idx2);

                end


                %% ----------------------------------------
                % Paired difference
                %
                % Difference = Task2 - Task1
                %% ----------------------------------------

                pairedDiff = beta2 - beta1;

                valid = isfinite(pairedDiff);

                beta1 = beta1(valid);
                beta2 = beta2(valid);
                pairedDiff = pairedDiff(valid);

                N_Paired = length(pairedDiff);

                if N_Paired < 2
                    continue
                end


                %% ----------------------------------------
                % Descriptive statistics
                %% ----------------------------------------

                Mean_Task1 = mean(beta1);
                Mean_Task2 = mean(beta2);

                MeanDifference = mean(pairedDiff);
                SDDifference   = std(pairedDiff);

                SEDifference = ...
                    SDDifference / sqrt(N_Paired);


                %% ----------------------------------------
                % Cohen's dz
                %% ----------------------------------------

                if SDDifference > 0

                    Cohen_dz = ...
                        MeanDifference / SDDifference;

                else

                    Cohen_dz = NaN;

                end


                %% ----------------------------------------
                % Hedges' gz
                %
                % Small-sample correction
                %% ----------------------------------------

                if isfinite(Cohen_dz)

                    J = 1 - ...
                        (3 / (4*N_Paired - 5));

                    Hedges_gz = ...
                        Cohen_dz * J;

                else

                    Hedges_gz = NaN;

                end


                %% ----------------------------------------
                % Effect-size classification
                %
                % Classification based on |Hedges gz|
                %% ----------------------------------------

                absG = abs(Hedges_gz);

                if isnan(absG)

                    EffectSize = "NA";

                elseif absG < 0.20

                    EffectSize = "Trivial";

                elseif absG < 0.50

                    EffectSize = "Small";

                elseif absG < 0.80

                    EffectSize = "Moderate";

                else

                    EffectSize = "Large";

                end


                %% ----------------------------------------
                % Optional paired t-test
                %
                % This is included for reference only.
                % It is NOT required to interpret Cohen dz.
                %% ----------------------------------------

                [~,pRaw,~,stats] = ...
                    ttest(beta2,beta1);

                tStatistic = stats.tstat;
                df = stats.df;


                %% ----------------------------------------
                % Save row
                %% ----------------------------------------

                Comparison = ...
                    task1 + "-" + task2;

                newRow = table(...
                    currentBand,...
                    currentHb,...
                    currentCh,...
                    currentSource,...
                    currentDetector,...
                    task1,...
                    task2,...
                    Comparison,...
                    N_Paired,...
                    Mean_Task1,...
                    Mean_Task2,...
                    MeanDifference,...
                    SDDifference,...
                    SEDifference,...
                    tStatistic,...
                    df,...
                    pRaw,...
                    Cohen_dz,...
                    Hedges_gz,...
                    EffectSize,...
                    'VariableNames',{...
                    'EEG_Band',...
                    'HbType',...
                    'Channel',...
                    'Source',...
                    'Detector',...
                    'Task1',...
                    'Task2',...
                    'Comparison',...
                    'N_Paired',...
                    'Mean_Task1_uM',...
                    'Mean_Task2_uM',...
                    'MeanDifference_uM',...
                    'SDDifference_uM',...
                    'SEDifference_uM',...
                    'tStatistic',...
                    'DF',...
                    'P_Raw',...
                    'Cohen_dz',...
                    'Hedges_gz',...
                    'EffectSize'});

                PairwiseEffectSizes = ...
                    [PairwiseEffectSizes; newRow];

            end
        end
    end
end


%% ============================================================
% BH-FDR correction of pairwise p-values
%
% Correction is performed across the six task comparisons
% within each band x Hb x channel model.
%
% This is useful descriptively even though the primary
% inference remains the overall Task F-test.
%% ============================================================

PairwiseEffectSizes.P_FDR = ...
    nan(height(PairwiseEffectSizes),1);

PairwiseEffectSizes.Significant_FDR = ...
    false(height(PairwiseEffectSizes),1);


[Gmodel,~,~,~] = findgroups(...
    PairwiseEffectSizes.EEG_Band,...
    PairwiseEffectSizes.HbType,...
    PairwiseEffectSizes.Channel);

uniqueGroups = unique(Gmodel);

for g = uniqueGroups'

    idx = Gmodel == g;

    p = PairwiseEffectSizes.P_Raw(idx);

    valid = isfinite(p);

    corrected = nan(size(p));

    if any(valid)

        corrected(valid) = ...
            bh_fdr(p(valid));

    end

    PairwiseEffectSizes.P_FDR(idx) = corrected;

end

PairwiseEffectSizes.Significant_FDR = ...
    PairwiseEffectSizes.P_FDR < 0.05;


%% ============================================================
% Save results
%% ============================================================

outputCSV = fullfile(...
    outputFolder,...
    'Aim2_Pairwise_CohenDz_HedgesGz.csv');

outputExcel = fullfile(...
    outputFolder,...
    'Aim2_Pairwise_CohenDz_HedgesGz.xlsx');

outputMAT = fullfile(...
    outputFolder,...
    'Aim2_Pairwise_CohenDz_HedgesGz.mat');


writetable(...
    PairwiseEffectSizes,...
    outputCSV);

writetable(...
    PairwiseEffectSizes,...
    outputExcel,...
    'Sheet','Pairwise_EffectSizes');

save(...
    outputMAT,...
    'PairwiseEffectSizes');


fprintf('\n==================================================\n');
fprintf('PAIRWISE EFFECT-SIZE ANALYSIS COMPLETE\n');
fprintf('==================================================\n');

fprintf('Number of comparisons calculated: %d\n',...
    height(PairwiseEffectSizes));

fprintf('\nFiles saved:\n');
fprintf('%s\n',outputCSV);
fprintf('%s\n',outputExcel);
fprintf('%s\n',outputMAT);


%% ============================================================
% Show largest effect sizes
%% ============================================================

validRows = ...
    isfinite(PairwiseEffectSizes.Hedges_gz);

ResultsSorted = ...
    PairwiseEffectSizes(validRows,:);

ResultsSorted.AbsHedges_gz = ...
    abs(ResultsSorted.Hedges_gz);

ResultsSorted = sortrows(...
    ResultsSorted,...
    'AbsHedges_gz',...
    'descend');

fprintf('\nLargest 20 pairwise effect sizes:\n');

disp(ResultsSorted(...
    1:min(20,height(ResultsSorted)),...
    {'EEG_Band',...
     'HbType',...
     'Channel',...
     'Comparison',...
     'N_Paired',...
     'MeanDifference_uM',...
     'Cohen_dz',...
     'Hedges_gz',...
     'EffectSize',...
     'P_Raw',...
     'P_FDR'}));


%% ============================================================
% Local function: Benjamini-Hochberg FDR
%% ============================================================

function pAdj = bh_fdr(p)

    p = p(:);

    m = length(p);

    [pSorted,sortIdx] = sort(p);

    ranks = (1:m)';

    adjustedSorted = ...
        pSorted .* m ./ ranks;

    % enforce monotonicity
    for i = m-1:-1:1

        adjustedSorted(i) = ...
            min(...
            adjustedSorted(i),...
            adjustedSorted(i+1));

    end

    adjustedSorted = ...
        min(adjustedSorted,1);

    pAdj = nan(size(p));

    pAdj(sortIdx) = ...
        adjustedSorted;

end