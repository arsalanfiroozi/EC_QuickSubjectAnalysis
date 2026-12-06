function MakeEvntStereo(dpath, subject, blocks)
% MakeEvntStereo(dpath, subject, blocks)
%
% Events are found with the mono mixes; this points each evnt(i).name at the
% matching stereo mix (replaces "mono" with "stereo" in the path) so the out
% structure is built from the stereo audio. Safe to run more than once.

for b = 1:numel(blocks)
    blk = ['B' num2str(blocks(b))];
    evntfile = fullfile(dpath, 'processed', blk, ['evnt_' subject '_' blk '.mat']);

    S = load(evntfile);           % keeps every saved variable (evnt, thisconfidencethreshold, ...)
    for i = 1:numel(S.evnt)
        S.evnt(i).name = replace(S.evnt(i).name, "mono", "stereo");
    end
    save(evntfile, '-struct', 'S');

    fprintf('%s: evnt now points to stereo mixes -> %s\n', blk, evntfile);
end
end
