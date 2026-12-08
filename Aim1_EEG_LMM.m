%% ============================================================
% Aim 1 EEG Linear Mixed Model Analysis
%
% Model:
% Outcome ~ Task + (1|SubjectID)
%
% Fixed effect:
%       Task
%
% Random effect:
%       SubjectID (random intercept)
%
% Outcomes:
%       MeanBandPower
%       SDBandPower
%
% Multiple comparisons:
%       Holm correction
%
% LMM coefficient contrasts using coefTest
% Pairwise task comparisons
%% ============================================================

clear;
clc;


%% ============================================================
% 1. Load EEG descriptive statistics
%% ============================================================

folder = '/Users/behnazj/Desktop/Levan/Data/AimEEG';

matFile = fullfile(folder,...
    'EEG_BeforePCA_BandPower_DescriptiveStatistics.mat');


load(matFile);


if ~exist('Results','var')
    error('Results table was not found');
end


fprintf('EEG Results loaded\n');


%% ============================================================
% 2. Prepare variables
%% ============================================================

Results.SubjectID = categorical(Results.SubjectID);
Results.Task = categorical(Results.Task);
Results.FrequencyBand = categorical(Results.FrequencyBand);
Results.EEGChannel = categorical(Results.EEGChannel);


% REST as reference
taskOrder = ["REST","PASAT","TAP","TWOBACK"];

availableTasks = categories(Results.Task);

taskOrder = taskOrder(ismember(taskOrder,...
    availableTasks));

Results.Task = reordercats(Results.Task,...
    taskOrder);



%% ============================================================
% 3. Define outcomes
%% ============================================================

outcomes = {
    'MeanBandPower'
    'SDBandPower'
};


bands = categories(Results.FrequencyBand);
channels = categories(Results.EEGChannel);



%% ============================================================
% 4. Initialize tables
%% ============================================================

LMMResults = table();

PostHocResults = table();


%% ============================================================
% 5. Run LMM models
%% ============================================================

for o = 1:length(outcomes)

    outcome = outcomes{o};


    for b = 1:length(bands)

        for c = 1:length(channels)


            fprintf('\n%s | %s | %s\n',...
                outcome,...
                bands{b},...
                channels{c});


            % Select band and channel

            T = Results(...
                Results.FrequencyBand == bands{b} & ...
                Results.EEGChannel == channels{c},:);


            % Remove missing values

            T = T(isfinite(T.(outcome)),:);


            if height(T)<5
                continue
            end


            T.SubjectID = categorical(T.SubjectID);
            T.Task = categorical(T.Task);



            %% ----------------------------
            % Fit LMM
            %% ----------------------------

            formula = sprintf(...
                '%s ~ Task + (1|SubjectID)',...
                outcome);



            try

                lme = fitlme(T,...
                    formula,...
                    'FitMethod','REML');



                %% Omnibus Task test

                A = anova(lme);


                taskIndex = strcmp(A.Term,'Task');


                if any(taskIndex)

                    FTask = A.FStat(taskIndex);
                    pTask = A.pValue(taskIndex);

                else

                    FTask = NaN;
                    pTask = NaN;

                end



                %% Save LMM result

                newRow = table(...
                    string(outcome),...
                    string(bands{b}),...
                    string(channels{c}),...
                    height(T),...
                    numel(unique(T.SubjectID)),...
                    FTask,...
                    pTask,...
                    NaN,...
                    false,...
                    lme.LogLikelihood,...
                    lme.ModelCriterion.AIC,...
                    lme.ModelCriterion.BIC,...
                    'VariableNames',...
                    {'Outcome',...
                    'FrequencyBand',...
                    'EEGChannel',...
                    'NObservations',...
                    'NSubjects',...
                    'F_Task',...
                    'P_Task',...
                    'P_Task_Holm',...
                    'Task_Significant',...
                    'LogLikelihood',...
                    'AIC',...
                    'BIC'});


                LMMResults = [LMMResults;newRow];



                % Store model information temporarily
                % for post-hoc later




            catch ME

                warning(ME.message);

            end


        end
    end
end



%% ============================================================
% 6. Holm correction separately for each outcome
%
% MeanBandPower:
%       5 bands × 16 channels
%
% SDBandPower:
%       5 bands × 16 channels
%
%% ============================================================


LMMResults.P_Task_Holm = NaN(height(LMMResults),1);


outcomeList = unique(LMMResults.Outcome);


for i = 1:length(outcomeList)


    idx = strcmp(LMMResults.Outcome,...
        outcomeList(i));


    LMMResults.P_Task_Holm(idx) = ...
        holmCorrection(LMMResults.P_Task(idx));


end



LMMResults.Task_Significant = ...
    LMMResults.P_Task_Holm < 0.05;

%% ============================================================
%  Run post-hoc only for Holm-significant models
%% ============================================================


PostHocResults = table();


sigModels = LMMResults(LMMResults.Task_Significant,:);


for s = 1:height(sigModels)


    outcome = sigModels.Outcome(s);
    band = sigModels.FrequencyBand(s);
    channel = sigModels.EEGChannel(s);
    nSubjects = sigModels.NSubjects(s);
    
    % Store omnibus corrected p-value
    omnibusPHolm = sigModels.P_Task_Holm(s);


    % Extract corresponding data

    T = Results(...
        Results.FrequencyBand == band & ...
        Results.EEGChannel == channel,:);


    T = T(isfinite(T.(outcome)),:);


    T.SubjectID = categorical(T.SubjectID);
    T.Task = categorical(T.Task);



    % Refit model

    formula = sprintf(...
        '%s ~ Task + (1|SubjectID)', outcome);


    lme = fitlme(T,...
        formula,...
        'FitMethod','REML');



    % Pairwise task comparisons

    comparisons = lmmTaskPostHoc(lme);



    % Holm correction for pairwise tests

    comparisons.P_Holm = ...
        holmCorrection(comparisons.P_Raw);


    comparisons.Significant = ...
        comparisons.P_Holm < 0.05;



    % Add identification

    comparisons = addvars(comparisons,...
        repmat(outcome,height(comparisons),1),...
        repmat(band,height(comparisons),1),...
        repmat(channel,height(comparisons),1),...
        repmat(omnibusPHolm,height(comparisons),1),...
        repmat(nSubjects,height(comparisons),1),...
        'Before','Task1',...
        'NewVariableNames',...
        {'Outcome',...
         'FrequencyBand',...
         'EEGChannel',...
         'Omnibus_P_Holm',...
         'NSubjects'});



    PostHocResults = [PostHocResults; comparisons];


end

%% ============================================================
% 7. Display results
%% ============================================================

disp('LMM RESULTS');
disp(LMMResults);


disp('POST HOC RESULTS');
disp(PostHocResults);



%% ============================================================
% 8. Append to MAT file
%% ============================================================

save(matFile,...
    'LMMResults',...
    'PostHocResults',...
    '-append');


fprintf('\nMAT file updated\n');



%% ============================================================
% 9. Add Excel sheets
%% ============================================================

xlsxFile = fullfile(folder,...
    'EEG_BeforePCA_BandPower_DescriptiveStatistics.xlsx');


writetable(LMMResults,...
    xlsxFile,...
    'Sheet','LMM_Results');


writetable(PostHocResults,...
    xlsxFile,...
    'Sheet','PostHoc_Results');


fprintf('\nExcel updated\n');



%% ============================================================
% 10. Holm correction function
%% ============================================================

function pAdjusted = holmCorrection(p)

    pAdjusted = nan(size(p));


    valid = ~isnan(p);

    pValid = p(valid);


    [pSorted,idx] = sort(pValid);


    m = length(pSorted);


    adjusted = zeros(size(pSorted));


    for i = 1:m

        adjusted(i)=min(1,...
            (m-i+1)*pSorted(i));

    end


    % enforce monotonicity

    for i=m-1:-1:1

        adjusted(i)=max(adjusted(i),adjusted(i+1));

    end


    pAdjusted(idx)=adjusted;

end

function PostHoc = lmmTaskPostHoc(lme)


coefNames = lme.CoefficientNames;


% Task names from coefficients
taskCoef = contains(coefNames,'Task_');

tasks = erase(coefNames(taskCoef),'Task_');
tasks = string(tasks);

preferredOrder = ["PASAT","TAP","TWOBACK"];

tasks = preferredOrder(ismember(preferredOrder,tasks));


% Add reference level REST
referenceTask = "REST";

allTasks = [referenceTask; string(tasks)];


PostHoc = table();



for i = 1:length(allTasks)

    for j = i+1:length(allTasks)


        task1 = allTasks(i);
        task2 = allTasks(j);


        C = zeros(1,length(coefNames));


        % Task1 contribution

        if task1 ~= referenceTask

            idx1 = strcmp(coefNames,...
                ['Task_' char(task1)]);

            C(idx1)=1;

        end


        % Task2 contribution

        if task2 ~= referenceTask

            idx2 = strcmp(coefNames,...
                ['Task_' char(task2)]);

            C(idx2)=-1;

        end



        % Contrast test

        [p,F,df1,df2] = coefTest(lme,C);
        
        
        beta = lme.Coefficients.Estimate;
        
        
        difference = C*beta;
        
        
        % Standard error of the contrast
        
        covBeta = lme.CoefficientCovariance;
        
        
        SE = sqrt(C*covBeta*C');




        newRow = table(...
            task1,...
            task2,...
            difference,...
            SE,...
            F,...
            df1,...
            df2,...
            p,...
            'VariableNames',...
            {'Task1',...
             'Task2',...
             'Difference',...
             'SE',...
             'F',...
             'DF1',...
             'DF2',...
             'P_Raw'});


        PostHoc=[PostHoc;newRow];


    end
end

end