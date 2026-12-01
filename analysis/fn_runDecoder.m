function decoder=fn_runDecoder(data1,data2,percTrain,varargin)
%FN_RUNDECODER Single-neuron LDA and within-animal linear SVM decoding.
% Inputs are real trials x matched neurons for two classes (data1 = positive).
% Legacy call fn_runDecoder(X1,X2,.8) now uses repeated stratified 5-fold CV.
% Options: Repeats (5), Seed (1), InnerFolds (3), TopFractions (.05:.05:1),
% BoxConstraint (1), Ridge (1e-6), Shuffle (false), Verbose (false).
% RemoveTopFractions ([]): when supplied, evaluate all neurons then remove
% these fractions of the best inner-CV-ranked neurons (values in [0,1)).
% cellAcc(:,1:2) = train/test BALANCED accuracy; popAcc uses all-neuron SVM.
% Every class retains ALL trials, even if the class counts differ.
if nargin<3||isempty(percTrain), percTrain=.8; end
validateattributes(percTrain,{'numeric'},{'scalar','>',0,'<',1,'finite'});
F=round(1/(1-percTrain));
assert(F>=2&&abs(percTrain-(1-1/F))<1e-10,'runDecoder:Fraction', ...
    'percTrain must equal 1-1/K for integer K>=2 (e.g. .8 for five folds).');
ip=inputParser;
addParameter(ip,'Repeats',5); addParameter(ip,'Seed',1); addParameter(ip,'InnerFolds',3);
addParameter(ip,'TopFractions',.05:.05:1); addParameter(ip,'BoxConstraint',1);
addParameter(ip,'RemoveTopFractions',[]);
addParameter(ip,'Ridge',1e-6); addParameter(ip,'Shuffle',false); addParameter(ip,'Verbose',false);
parse(ip,varargin{:}); o=ip.Results;
validateattributes(o.Repeats,{'numeric'},{'scalar','integer','positive'});
validateattributes(o.Seed,{'numeric'},{'scalar','integer','nonnegative','<=',2^32-1});
validateattributes(o.InnerFolds,{'numeric'},{'scalar','integer','>=',2});
validateattributes(o.TopFractions,{'numeric'},{'vector','nonempty','positive','<=',1,'finite'});
if ~isempty(o.RemoveTopFractions)
    validateattributes(o.RemoveTopFractions,{'numeric'},{'vector','real','>=',0,'<',1,'finite'});
    o.RemoveTopFractions=unique([0 reshape(o.RemoveTopFractions,1,[])]);
end
validateattributes(o.BoxConstraint,{'numeric'},{'scalar','positive','finite'});
validateattributes(o.Ridge,{'numeric'},{'scalar','positive','finite'});
validateattributes(o.Shuffle,{'numeric','logical'},{'scalar','binary'});
for X={data1,data2}, validateattributes(X{1},{'numeric'},{'2d','real','finite','nonempty'}); end
assert(size(data1,2)==size(data2,2),'runDecoder:Neurons','Inputs must have the same neuron columns.');
N=[size(data1,1),size(data2,1)]; n=size(data1,2); R=o.Repeats; S=F*R;
assert(all(N>=F)&all(N-ceil(N/F)>=2),'runDecoder:Trials', ...
    'Each class needs at least K trials and two training trials per fold.');
assert(exist('fitcsvm','file')==2,'runDecoder:Toolbox','Linear SVM requires Statistics and Machine Learning Toolbox (fitcsvm).');
o.TopFractions=unique([reshape(o.TopFractions,1,[]) 1]);
[subsetCounts,fractions,removedFractions,allIndex]=subsetPlan(n,o); Q=numel(subsetCounts);
stream=RandStream('mt19937ar','Seed',o.Seed);
% fitcsvm may use the global stream; isolate it and restore it on return.
oldRng=rng; restoreRng=onCleanup(@()rng(oldRng)); %#ok<NASGU>
rng(o.Seed,'twister');
X={double(data1),double(data2)}; foldId={zeros(N(1),R),zeros(N(2),R)};
count=zeros(S,2,2); cellCorrect=zeros(n,S,2,2); popCorrect=zeros(Q,S,2,2);
W=zeros(n,S); midpoint=W; svmW=zeros(n,Q,S); svmBias=zeros(Q,S); rankings=zeros(n,S);
if o.Shuffle, shCell=cellCorrect; shPop=popCorrect; shW=W; shSvm=zeros(n,S); end
% Generate outer folds before any inner/randomized operations.
for rep=1:R
    for cls=1:2, foldId{cls}(:,rep)=partition(N(cls),F,stream); end
end
for rep=1:R
    for fold=1:F
        s=(rep-1)*F+fold;
        train=cell(1,2); test=train;
        for cls=1:2
            held=foldId{cls}(:,rep)==fold;
            train{cls}=X{cls}(~held,:); test{cls}=X{cls}(held,:);
            count(s,:,cls)=[size(train{cls},1),size(test{cls},1)];
        end
        z=runFold(train,test,o,stream);
        cellCorrect(:,s,:,:)=reshape(z.cellCorrect,n,1,2,2);
        popCorrect(:,s,:,:)=reshape(z.popCorrect,Q,1,2,2);
        W(:,s)=z.w; midpoint(:,s)=z.mid; rankings(:,s)=z.ranking;
        svmW(:,:,s)=z.svmW; svmBias(:,s)=z.svmBias;
        if o.Shuffle
            % Shuffle labels WITHIN disjoint train/test pools, preserving counts.
            z=runFold(shuffleClasses(train,stream),shuffleClasses(test,stream),o,stream);
            shCell(:,s,:,:)=reshape(z.cellCorrect,n,1,2,2);
            shPop(:,s,:,:)=reshape(z.popCorrect,Q,1,2,2);
            shW(:,s)=z.w; shSvm(:,s)=z.svmW(:,allIndex);
        end
        if o.Verbose, fprintf('Decoder: repeat %d/%d, fold %d/%d\n',rep,R,fold,F); end
    end
end
[decoder.cellAcc,decoder.cellAccSEM,decoder.cellAccByRepeat,decoder.cellAccBySplit]=aggregate(cellCorrect,count,F,R);
[popAcc,popSEM,popRepeat,popSplit]=aggregate(popCorrect,count,F,R);
decoder.cellW=mean(W,2); decoder.cellWBySplit=W;
decoder.cellThreshold=mean(midpoint,2); decoder.cellThresholdBySplit=midpoint;
decoder.cellBiasBySplit=-W.*midpoint;
decoder.popW=mean(reshape(svmW(:,allIndex,:),n,S),2);
decoder.popAcc=popAcc(allIndex,:); decoder.popAccSEM=popSEM(allIndex,:);
decoder.population=struct('method','linear SVM','fractions',fractions, ...
    'removedFractions',removedFractions,'nRemoved',n-subsetCounts,'allNeuronIndex',allIndex, ...
    'nNeurons',subsetCounts,'accuracy',popAcc,'sem',popSEM, ...
    'accuracyByRepeat',popRepeat,'accuracyBySplit',popSplit, ...
    'weights',mean(svmW,3),'weightsBySplit',svmW,'bias',mean(svmBias,2),'biasBySplit',svmBias);
decoder.cv=struct('foldAssignments',{foldId},'nFolds',F,'nRepeats',R, ...
    'classCounts',N,'countsBySplit',count,'ranking',rankings, ...
    'cellCorrect',cellCorrect,'populationCorrect',popCorrect);
decoder.options=o; decoder.estimation='Real-trial CV; balanced class accuracy; SEM across repeat estimates, not independent animals.';
decoder.positiveClass='data1'; decoder.population.ranking='Inner-CV single-neuron LDA accuracy; refit SVM on each top subset.';
if ~isempty(o.RemoveTopFractions)
    decoder.population.ranking='Inner-CV single-neuron LDA accuracy; remove best neurons and refit linear SVM on remaining neurons.';
end
correlation=corrcoef(W); correlation(eye(size(correlation))==1)=NaN;
decoder.cellW_corrRep=mean(correlation(:),'omitnan');
decoder.cellAccShuf=[]; decoder.cellWShuf=[]; decoder.popAccShuf=[]; decoder.popWShuf=[];
if o.Shuffle
    decoder.cellAccShuf=aggregate(shCell,count,F,R);
    accuracy=aggregate(shPop,count,F,R); decoder.popAccShuf=accuracy(allIndex,:);
    decoder.cellWShuf=mean(shW,2); decoder.popWShuf=mean(shSvm,2);
end
end

function z=runFold(train,test,o,stream)
n=size(train{1},2); counts=subsetPlan(n,o); Q=numel(counts);
% Each inner training observation is predicted once, with class-specific counts.
J=min(o.InnerFolds,min(cellfun(@(x)size(x,1),train)));
ids={partition(size(train{1},1),J,stream),partition(size(train{2},1),J,stream)};
correct=zeros(n,2);
for fold=1:J
    fit={train{1}(ids{1}~=fold,:),train{2}(ids{2}~=fold,:)};
    [w,mid]=lda(fit,o.Ridge);
    for cls=1:2
        score=(train{cls}(ids{cls}==fold,:)-mid').*w';
        if cls==2, score=-score; end
        correct(:,cls)=correct(:,cls)+sum(double(score>0)+.5*double(score==0),1)';
    end
end
rankAccuracy=mean(correct./[size(train{1},1) size(train{2},1)],2);
[~,z.ranking]=sort(rankAccuracy,'descend');
[z.w,z.mid]=lda(train,o.Ridge);
z.cellCorrect=zeros(n,2,2); z.popCorrect=zeros(Q,2,2);
for split=1:2
    if split==1, A=train; else, A=test; end
    for cls=1:2
        score=(A{cls}-z.mid').*z.w'; if cls==2, score=-score; end
        z.cellCorrect(:,split,cls)=sum(double(score>0)+.5*double(score==0),1)';
    end
end
% Fit one SVM per distinct subset size, always on synchronized real trial rows.
z.svmW=zeros(n,Q); z.svmBias=zeros(Q,1);
for number=unique(counts)
    if isempty(o.RemoveTopFractions)
        chosen=z.ranking(1:number);
    else
        chosen=z.ranking(n-number+1:end);
    end
    A=[train{1}(:,chosen);train{2}(:,chosen)];
    mu=mean(A,1); scale=std(A,0,1); scale(scale==0)=1;
    standardized=(A-mu)./scale;
    y=[ones(size(train{1},1),1);-ones(size(train{2},1),1)];
    if all(std(A,0,1)==0)
        w=zeros(number,1); bias=0;
    else
        svm=fitcsvm(standardized,y,'KernelFunction','linear','Standardize',false, ...
            'ClassNames',[-1;1],'Prior','uniform','BoxConstraint',o.BoxConstraint,'Solver','SMO');
        w=svm.Beta./scale'; bias=svm.Bias-mu*w;
    end
    locations=find(counts==number);
    for q=locations
        z.svmW(chosen,q)=w; z.svmBias(q)=bias;
        for split=1:2
            if split==1, B=train; else, B=test; end
            for cls=1:2
                score=B{cls}(:,chosen)*w+bias; if cls==2, score=-score; end
                z.popCorrect(q,split,cls)=sum(double(score>0)+.5*double(score==0));
            end
        end
    end
end
end

function [counts,fractions,removed,allIndex]=subsetPlan(n,o)
if isempty(o.RemoveTopFractions)
    fractions=o.TopFractions; counts=ceil(n*fractions);
    removed=nan(size(fractions)); allIndex=numel(fractions);
else
    removed=o.RemoveTopFractions; fractions=1-removed;
    counts=n-min(n-1,floor(n*removed+1e-12)); allIndex=1;
end
end

function [w,mid]=lda(A,ridge)
mu1=mean(A{1},1)'; mu2=mean(A{2},1)';
variance=(var(A{1},0,1)'+var(A{2},0,1)')/2;
base=max(mean(variance),eps); w=(mu1-mu2)./(variance+ridge*base);
mid=(mu1+mu2)/2;
end
function ids=partition(N,K,stream)
ids=zeros(N,1); ids(randperm(stream,N))=mod(0:N-1,K)+1;
end
function B=shuffleClasses(A,stream)
X=[A{1};A{2}]; order=randperm(stream,size(X,1)); N=size(A{1},1);
B={X(order(1:N),:),X(order(N+1:end),:)};
end
function [accuracy,se,byRepeat,bySplit]=aggregate(correct,counts,F,R)
P=size(correct,1); bySplit=zeros(P,F*R,2); byRepeat=zeros(P,R,2);
for split=1:2
    for cls=1:2
        bySplit(:,:,split)=bySplit(:,:,split)+.5*correct(:,:,split,cls)./reshape(counts(:,split,cls),1,[]);
        for rep=1:R
            ids=(rep-1)*F+(1:F);
            byRepeat(:,rep,split)=byRepeat(:,rep,split)+ ...
                .5*sum(correct(:,ids,split,cls),2)/sum(counts(ids,split,cls));
        end
    end
end
accuracy=reshape(mean(byRepeat,2),P,2);
if R>1, se=reshape(std(byRepeat,0,2)/sqrt(R),P,2); else, se=nan(P,2); end
end
