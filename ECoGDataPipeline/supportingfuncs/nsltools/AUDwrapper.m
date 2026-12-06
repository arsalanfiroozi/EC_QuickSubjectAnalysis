function [in, out]  = AUDwrapper (w,f,normflag,padflag)
%
%
% normflag:
%   0: no normalization
%   1: unit variance, unchanged mean
%   2: zero mean, unit standard deviation
%   3: minimum 0, maximum 1
%   4: passed through a sigmoid, good for DNN
%   5: passed through a tanh nonlinearity, between 0 and 1
% padflag:
%   0: repeat the first and last
%   1: zero padding

% version 1. Nima, 2015 (if you change, document it)

% w: sound or Z_D_A
w = (w-mean(w(:)))/std(w(:));

y = wav2aud(w,[10 10 -2 log2(f/16000)]);
y = y'.^.33;
switch normflag
    case 0;
    case 1
        load mmss;
        y = bsxfun(@rdivide,y,ss1);
    case 2
        load mmss;
        y = bsxfun(@minus,y,mm);
        y = bsxfun(@rdivide,y,ss1);
    case 3
        load mxmn;
        y = bsxfun(@minus,y,mn);
        y = bsxfun(@rdivide,y,mx);
    case 4
        load mmss;
        y = bsxfun(@minus,y,mm);
        y = bsxfun(@rdivide,y,ss1);
        y = sigmoid_DNN(y/5);
    case 5
        load mmss;
        y = bsxfun(@rdivide,y,ss1);
        y = tanh(y/10);
        
end
in = y;
Point = size(in,1);len = size(in,2);
numDims = 1408;
nPadFrames = 5;
contextWindowFrames = 11;
% prepare features - create context window of 11 frames and then vectorize
switch padflag
    case 0
        y = [repmat(y(:,1), 1, nPadFrames), y , repmat(y(:,end), 1, nPadFrames)];
    case 1  
        y = [zeros(Point,nPadFrames), y , zeros(Point,nPadFrames)];
end
frameIdx = nPadFrames+1:size(y,2)-nPadFrames;
thisMbsz = length(frameIdx);
ndx = frameIdx;
ndx2 = repmat(ndx,contextWindowFrames,1) + repmat((0:contextWindowFrames-1)' - nPadFrames,1,thisMbsz);
ndx2 = ndx2(:);
out = reshape( y(:,ndx2), numDims, thisMbsz);









