function BuildStimOrder(dpath, blocks, pathPlayed, correspondingPTNs, discarded_trials)
% BuildStimOrder(dpath, blocks, pathPlayed, correspondingPTNs, discarded_trials)
%
% Writes  <dpath>/processed/B#/stimulus/StimOrder.mat  for each block, listing
% the played .wav files in the order they were played.
%
% Inputs:
%   dpath             subject data folder, e.g. '../../../NeuralData/ns-229/'
%   blocks            block numbers, e.g. [1] or [1 2]
%   pathPlayed        folder of the played (mono) mixes. Files are named
%                     <block>_<trial>_*.wav and are sorted by (block, trial),
%                     so the k-th sorted file is played trial k (PTN index k).
%   correspondingPTNs cell array, one entry per block: PTN indices played in it
%   discarded_trials  PTN indices to leave out (e.g. connection issues)
%
% Saved variables:
%   StimOrder  1xN cell of full .wav paths (used by NeuralFindEvent_Audio_NAPLab)
%   StimPTN    1xN PTN index of each StimOrder entry (used by AddSpatialCondition)

pathPlayed = char(pathPlayed);

files = dir(fullfile(pathPlayed, '*.wav'));
names = {files.name};
names = names(~startsWith(names, '.'));   % skip macOS '._' metadata files

if isempty(names)
    error('BuildStimOrder:noFiles', 'No .wav files found in %s', pathPlayed);
end

tok = regexp(names, '^(\d+)_(\d+)_', 'tokens', 'once');
bad = cellfun(@isempty, tok);
if any(bad)
    error('BuildStimOrder:badName', 'Unexpected file name(s) in %s:\n%s', ...
        pathPlayed, strjoin(names(bad), newline));
end
nums = cellfun(@str2double, tok, 'UniformOutput', false);
nums = vertcat(nums{:});

[~, idx] = sortrows(nums, [1 2]);
names = names(idx);

for b = 1:numel(blocks)
    PTNs = correspondingPTNs{b};
    StimPTN = PTNs(~ismember(PTNs, discarded_trials));
    StimPTN = reshape(StimPTN, 1, []);

    if max(StimPTN) > numel(names)
        error('BuildStimOrder:tooFewFiles', ...
            'PTN %d requested but only %d files in %s', max(StimPTN), numel(names), pathPlayed);
    end

    StimOrder = cellfun(@(n) [pathPlayed '/' n], names(StimPTN), 'UniformOutput', false);

    stimdir = fullfile(dpath, 'processed', ['B' num2str(blocks(b))], 'stimulus');
    if ~exist(stimdir, 'dir')
        mkdir(stimdir);
    end
    save(fullfile(stimdir, 'StimOrder.mat'), 'StimOrder', 'StimPTN');

    fprintf('B%d: StimOrder with %d trials (%d discarded) -> %s\n', blocks(b), ...
        numel(StimOrder), numel(PTNs) - numel(StimPTN), fullfile(stimdir, 'StimOrder.mat'));
end
end
