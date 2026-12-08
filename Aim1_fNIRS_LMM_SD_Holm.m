%% ============================================================
% Aim 1 fNIRS Linear Mixed Model Analysis
%
% Outcome:
%       TemporalSDClean_uM
%
% Model:
%       TemporalSDClean_uM ~ Task + (1|SubjectID)
%
% Fixed effect:
%       Task
%
% Random effect:
%       SubjectID random intercept
%
% Separate analysis:
%       HbO
%       HbR
%
% Multiple comparison:
%       Holm correction separately for HbO and HbR
%
%% ============================================================

clear;
clc;


%% ============================================================
% 1. Load fNIRS descriptive statistics
%% ============================================================


folder = '/Users/behnazj/Desktop/Levan/Data/AimfNIRS/fNIRS';


matFile = fullfile(folder,...
    'fNIRS_Aim1_NuisanceClean_Mean_SD_Statistics.mat');


load(matFile);


if ~exist('Results','var')

    error('Results table not found');

end


fprintf('fNIRS Results loaded\n');



%% ============================================================
% 2. Prepare variables
%% ============================================================


Results.SubjectID = categorical(Results.SubjectID);

Results.Task = categorical(Results.Task);

Results.HbType = categorical(Results.HbType);

Results.ChannelLabel = categorical(Results.ChannelLabel);



%% ============================================================
% 3. Task order
%
% REST is reference
%% ============================================================


taskOrder = ["REST","PASAT","TAP","TWOBACK"];


availableTasks = categories(Results.Task);


taskOrder = taskOrder(ismember(taskOrder,...
    availableTasks));


Results.Task = reordercats(Results.Task,...
    taskOrder);



%% ============================================================
% 4. Outcome
%% ============================================================


outcome = 'TemporalSDClean_uM';



%% ============================================================
% 5. Hb types and channels
%% ============================================================


HbTypes = categories(Results.HbType);


channels = categories(Results.ChannelLabel);



%% ============================================================
% Initialize tables
%% ============================================================


LMMResults = table();

PostHocResults = table();



%% ============================================================
% 6. Run LMM for each Hb type and channel
%% ============================================================


for h = 1:length(HbTypes)


    hb = HbTypes{h};


    for c = 1:length(channels)


        channel = channels{c};



        fprintf('\n%s | %s\n',...
            hb,...
            channel);



        % Select data

        T = Results(...
            Results.HbType == hb & ...
            Results.ChannelLabel == channel,...
            :);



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



            %% Task omnibus test

            A = anova(lme);



            idx = strcmp(A.Term,'Task');


            if any(idx)

                FTask = A.FStat(idx);

                pTask = A.pValue(idx);

            else

                FTask = NaN;

                pTask = NaN;

            end



            %% Save model result


            newRow = table(...
                string(hb),...
                string(channel),...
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
                {'HbType',...
                'Channel',...
                'NObservations',...
                'NSubjects',...
                'F_Task',...
                'P_Task',...
                'P_Task_Holm',...
                'Task_Significant',...
                'LogLikelihood',...
                'AIC',...
                'BIC'});



            LMMResults = [LMMResults; newRow];



        catch ME

            warning(ME.message);

        end


    end

end



%% ============================================================
% 7. Holm correction separately for HbO and HbR
%% ============================================================


LMMResults.P_Task_Holm = NaN(height(LMMResults),1);


hbList = unique(LMMResults.HbType);



for i = 1:length(hbList)


    idx = strcmp(LMMResults.HbType,...
        hbList(i));


    LMMResults.P_Task_Holm(idx)=...
        holmCorrection(...
        LMMResults.P_Task(idx));


end



LMMResults.Task_Significant = ...
    LMMResults.P_Task_Holm < 0.05;



%% ============================================================
% 8. Post-hoc comparisons
%% ============================================================


sigModels = LMMResults(...
    LMMResults.Task_Significant,...
    :);



for s = 1:height(sigModels)


    hb = sigModels.HbType(s);

    channel = sigModels.Channel(s);


    omnibusPHolm = sigModels.P_Task_Holm(s);

    nSubjects = sigModels.NSubjects(s);



    T = Results(...
        Results.HbType == hb & ...
        Results.ChannelLabel == channel,...
        :);



    T = T(isfinite(T.(outcome)),:);



    T.SubjectID = categorical(T.SubjectID);

    T.Task = categorical(T.Task);



    lme = fitlme(T,...
        'TemporalSDClean_uM ~ Task + (1|SubjectID)',...
        'FitMethod','REML');



    comparisons = lmmTaskPostHoc(lme);



    comparisons.P_Holm = ...
        holmCorrection(comparisons.P_Raw);


    comparisons.Significant = ...
        comparisons.P_Holm < 0.05;



    comparisons = addvars(comparisons,...
        repmat(hb,height(comparisons),1),...
        repmat(channel,height(comparisons),1),...
        repmat(omnibusPHolm,height(comparisons),1),...
        repmat(nSubjects,height(comparisons),1),...
        'Before','Task1',...
        'NewVariableNames',...
        {'HbType',...
        'Channel',...
        'Omnibus_P_Holm',...
        'NSubjects'});



    PostHocResults = ...
        [PostHocResults; comparisons];


end



%% ============================================================
% 9. Save MAT file
%% ============================================================


save(matFile,...
    'LMMResults',...
    'PostHocResults',...
    '-append');


fprintf('\nMAT file updated\n');



%% ============================================================
% 10. Save Excel
%% ============================================================


xlsxFile = fullfile(folder,...
    'fNIRS_Aim1_NuisanceClean_Mean_SD_Statistics.xlsx');


writetable(LMMResults,...
    xlsxFile,...
    'Sheet','LMM_SD_Results',...
    'WriteMode','overwritesheet');


writetable(PostHocResults,...
    xlsxFile,...
    'Sheet','PostHoc_SD_Results',...
    'WriteMode','overwritesheet');


fprintf('\nExcel updated\n');

% Report only Holm-significant LMM omnibus results and their model-based contrasts.
fprintf('\nHolm-significant LMM Task effects:\n');
disp(LMMResults(LMMResults.Task_Significant, :));
fprintf('\nLMM post-hoc contrasts for those significant models:\n');
disp(PostHocResults);




%% ============================================================
% Function: Pairwise Task contrasts
%% ============================================================


function PostHoc = lmmTaskPostHoc(lme)


coefNames = lme.CoefficientNames;


taskCoef = contains(coefNames,'Task_');


tasks = erase(coefNames(taskCoef),'Task_');


tasks = string(tasks);



preferredOrder = ["PASAT","TAP","TWOBACK"];


tasks = preferredOrder(ismember(preferredOrder,tasks));



referenceTask = "REST";


allTasks = [referenceTask, tasks];  % Horizontal concatenation of task labels



PostHoc = table();



for i = 1:length(allTasks)


    for j = i+1:length(allTasks)


        task1 = allTasks(i);

        task2 = allTasks(j);



        C = zeros(1,length(coefNames));



        if task1 ~= referenceTask

            idx1 = strcmp(coefNames,...
                ['Task_' char(task1)]);

            C(idx1)=1;

        end



        if task2 ~= referenceTask

            idx2 = strcmp(coefNames,...
                ['Task_' char(task2)]);

            C(idx2)=-1;

        end



        [p,F,df1,df2] = coefTest(lme,C);



        beta = lme.Coefficients.Estimate;


        difference = C*beta;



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



        PostHoc = [PostHoc; newRow];


    end

end


end



%% ============================================================
% Function: Holm correction
%% ============================================================


function pAdjusted = holmCorrection(p)

% Correct Holm step-down familywise-error adjustment.
% Missing or invalid values remain NaN.
% Sort -> multiply by decreasing number of tests -> running MAX from
% smallest to largest p-value -> restore the original order.

pAdjusted = NaN(size(p));
valid = isfinite(p) & p >= 0 & p <= 1;
pValid = p(valid);

if isempty(pValid)
    return;
end

[pSorted, sortIdx] = sort(pValid(:), 'ascend');
m = numel(pSorted);
adjustedSorted = min(1, pSorted .* (m:-1:1)');
adjustedSorted = cummax(adjustedSorted);  % Important: forward, not backward

adjustedOriginal = zeros(m,1);
adjustedOriginal(sortIdx) = adjustedSorted;
pAdjusted(valid) = adjustedOriginal;

end
