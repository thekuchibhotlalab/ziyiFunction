function tempFun(filename)

load(filename,'sessionInfoBeh');
%{
biasBin = 100;
[trialInfo.T1bias_bin100,trialInfo.T1acc_bin100,~,~,~,~,~,arL,arR] = ...
    fn_getAccBiasSmooth(trialInfo.stimuli,trialInfo.responseType,biasBin,'task1');
trialInfo.T1ar_bin100 = (arL+arR) / 2;

biasBin = 40;
[trialInfo.T1bias_bin40,trialInfo.T1acc_bin40,~,~,~,~,~,arL,arR] = ...
    fn_getAccBiasSmooth(trialInfo.stimuli,trialInfo.responseType,biasBin,'task1');
trialInfo.T1ar_bin40 = (arL+arR) / 2;

biasBin = 100;
[trialInfo.T2bias_bin100,trialInfo.T2acc_bin100,~,~,~,~,~,arL,arR] = ...
    fn_getAccBiasSmooth(trialInfo.stimuli,trialInfo.responseType,biasBin,'task2');
trialInfo.T2ar_bin100 = (arL+arR) / 2;

biasBin = 40;
[trialInfo.T2bias_bin40,trialInfo.T2acc_bin40,~,~,~,~,~,arL,arR] = ...
    fn_getAccBiasSmooth(trialInfo.stimuli,trialInfo.responseType,biasBin,'task2');
trialInfo.T2ar_bin40 = (arL+arR) / 2;
%}
save([filename(1:end-4) '_sessionInfoBeh.mat'],'sessionInfoBeh');
end 