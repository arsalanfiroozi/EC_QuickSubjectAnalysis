function AddSpatialCondition(dpath, subject, blocks, whichdata, normout, separated_trials, colocated_trials)
% AddSpatialCondition(dpath, subject, blocks, whichdata, normout, separated_trials, colocated_trials)
%
% Adds two fields to every trial of the saved out structure
% (<dpath>/processed/B#/out_<subject>_B#_<whichdata>[_norm].mat):
%   out(i).PTN      played-trial index of this trial (1..56, in played order)
%   out(i).spatial  'separated', 'colocated', or 'unknown' if the PTN is in neither list
%
% separated_trials / colocated_trials are PTN indices, set in the subject script.
% Trials are matched to PTNs by stimulus name through StimOrder.mat (written by
% BuildStimOrder), because out is sorted by name, not by play order.

overlap = intersect(separated_trials, colocated_trials);
if ~isempty(overlap)
    error('AddSpatialCondition:overlap', ...
        'PTN(s) listed as both separated and colocated: %s', mat2str(overlap));
end

for b = 1:numel(blocks)
    blk = ['B' num2str(blocks(b))];
    blkdir = fullfile(dpath, 'processed', blk);

    outname = ['out_' subject '_' blk '_' whichdata];
    if normout
        outname = [outname '_norm'];
    end
    outfile = fullfile(blkdir, [outname '.mat']);
    if ~exist(outfile, 'file')
        error('AddSpatialCondition:noOut', 'Out file not found (was it saved?): %s', outfile);
    end

    stim = load(fullfile(blkdir, 'stimulus', 'StimOrder.mat'));
    if ~isfield(stim, 'StimPTN')
        error('AddSpatialCondition:noStimPTN', ...
            'StimOrder.mat has no StimPTN; re-run the StimOrder step (BuildStimOrder) for %s.', blk);
    end
    [~, stimnames] = cellfun(@fileparts, stim.StimOrder, 'UniformOutput', false);

    load(outfile, 'out');
    for i = 1:numel(out)
        k = find(strcmp(stimnames, out(i).name), 1);
        if isempty(k)
            out(i).PTN = NaN;
        else
            out(i).PTN = stim.StimPTN(k);
        end

        if ismember(out(i).PTN, separated_trials)
            out(i).spatial = 'separated';
        elseif ismember(out(i).PTN, colocated_trials)
            out(i).spatial = 'colocated';
        else
            out(i).spatial = 'unknown';
        end
    end

    save(outfile, 'out', '-v7.3');

    labels = {out.spatial};
    fprintf('%s: %d separated, %d colocated, %d unknown -> %s\n', blk, ...
        sum(strcmp(labels, 'separated')), sum(strcmp(labels, 'colocated')), ...
        sum(strcmp(labels, 'unknown')), outfile);
    if any(strcmp(labels, 'unknown'))
        warning('AddSpatialCondition:unknown', ...
            '%s: trials with no spatial label (PTN): %s', blk, mat2str([out(strcmp(labels, 'unknown')).PTN]));
    end
end
end
