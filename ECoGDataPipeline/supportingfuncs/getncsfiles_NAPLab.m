function [files, seg] = getncsfiles_NAPLab(blockpath, prefix, segment)
% getncsfiles_NAPLab  List the non-empty Neuralynx .ncs files of one group.
%
%   [files, seg] = getncsfiles_NAPLab(blockpath, prefix)
%   [files, seg] = getncsfiles_NAPLab(blockpath, prefix, segment)
%
% Inputs:
%   blockpath : folder holding the raw Neuralynx files, e.g.
%               <datapath>/original/B1
%   prefix    : file-name prefix identifying the group, e.g. 'CSC' for the
%               continuously-sampled neural channels or 'BNC' for the analog
%               BNC inputs. Matched case-insensitively against names of the
%               form <prefix><n>.ncs or <prefix><n>_<ssss>.ncs
%   segment   : (optional) which acquisition segment to take:
%                 24 or '0024'  - the files whose name ends _0024
%                 'none' or 0   - the UN-SUFFIXED files (CSC1.ncs), which is
%                                 where Pegasus puts the data when the run was
%                                 never restarted
%                 [] (default)  - work it out, which only succeeds if exactly
%                                 one segment holds data
%               Say which one you mean whenever more than one could hold data.
%               Whether the data sits in the un-suffixed files or in a _NNNN
%               set differs from recording to recording, so neither is a safe
%               thing to hard-code.
%
% Outputs:
%   files : struct array, one entry per channel, sorted by ASCENDING CHANNEL
%           NUMBER (not by file name - 'CSC10' must not sort before 'CSC2'),
%           with fields:
%              .name    file name
%              .path    full path
%              .chan    channel number parsed from the name (CSC7 -> 7)
%              .segment segment string ('' for an unsuffixed file)
%              .bytes   file size
%   seg   : the segment string that was selected
%
% Why this exists:
%   Neuralynx/Pegasus starts a new file per acquisition segment and appends
%   an index to the name (CSC1.ncs, CSC1_0001.ncs, ... CSC1_0024.ncs). Files
%   for a segment in which nothing was written are left as 16 kB header-only
%   stubs. Picking files by name alone therefore mixes real data with stubs,
%   and concatenating segments silently splices across a break in the
%   recording. This function keeps only files that contain records and
%   refuses to guess when several segments hold data.
%
% Written: 12/2025 for the Attention Switch pipeline (Neuralynx / Pegasus ATLAS)

NLX_HEADER_BYTES = 16 * 1024;

if ~exist('segment','var'), segment = []; end

% Resolve the segment request into wantseg (the suffix to match) plus an
% explicit auto flag. '' is a legal answer meaning "the un-suffixed files", so
% emptiness alone cannot be used to mean "auto".
autoseg = false;
wantseg = '';
if ischar(segment) || (exist('isstring','builtin') && isstring(segment))
    segment = char(segment);
    if isempty(segment)
        autoseg = true;
    elseif any(strcmpi(segment, {'none','nosuffix','no-suffix','bare'}))
        wantseg = '';                       % the un-suffixed files
    else
        wantseg = segment;
    end
elseif isnumeric(segment) || islogical(segment)
    if isempty(segment)
        autoseg = true;
    elseif segment == 0
        wantseg = '';                       % the un-suffixed files
    else
        wantseg = sprintf('%04d', double(segment));
    end
else
    error('getncsfiles_NAPLab: segment must be a number, a string, or [].');
end

if ~exist(blockpath,'dir')
    error('getncsfiles_NAPLab: folder not found: %s', blockpath);
end

d = dir(fullfile(blockpath, '*.ncs'));
d = d(~[d.isdir]);

pat = ['^' regexptranslate('escape', prefix) '(\d+)(?:_(\d+))?\.ncs$'];

files = struct('name', {}, 'path', {}, 'chan', {}, 'segment', {}, 'bytes', {});
nstub = 0;
for i = 1:numel(d)
    tok = regexp(d(i).name, pat, 'tokens', 'once', 'ignorecase');
    if isempty(tok), continue; end

    if d(i).bytes <= NLX_HEADER_BYTES
        nstub = nstub + 1;     % header-only stub, no records
        continue
    end

    k = numel(files) + 1;
    files(k).name    = d(i).name;
    files(k).path    = fullfile(blockpath, d(i).name);
    files(k).chan    = str2double(tok{1});
    if numel(tok) > 1 && ~isempty(tok{2})
        files(k).segment = tok{2};
    else
        files(k).segment = '';
    end
    files(k).bytes   = d(i).bytes;
end

if nstub > 0
    fprintf('      (%s: skipped %d header-only stub file(s) with no records)\n', ...
            prefix, nstub);
end

if isempty(files)
    seg = '';
    return
end

%% Pick the segment

segs = unique({files.segment});
if autoseg
    if numel(segs) > 1
        msg = sprintf('getncsfiles_NAPLab: %s files with data exist in %d segments:\n', ...
                      prefix, numel(segs));
        for i = 1:numel(segs)
            n = sum(strcmp({files.segment}, segs{i}));
            if isempty(segs{i}), lbl = '(no suffix)'; else, lbl = segs{i}; end
            msg = [msg sprintf('   %-12s %d channel file(s)\n', lbl, n)];
        end
        msg = [msg sprintf(['Pick one explicitly: set nlxopts.hassuffix = true and ' ...
               'nlxopts.suffix to the number above, or hassuffix = false for the ' ...
               'un-suffixed set. Segments are separate acquisition runs; joining ' ...
               'them end to end would splice across a break in the recording.\n'])];
        error('%s', msg);
    end
    seg = segs{1};
else
    seg = wantseg;
    if ~ismember(seg, segs)
        error(['getncsfiles_NAPLab: no %s file with data for segment ''%s''. ' ...
               'Segments present: %s. Point nlxopts at one of those: ' ...
               'hassuffix = false for the un-suffixed files, or ' ...
               'hassuffix = true with suffix = <the number above>.'], ...
               prefix, ternary(isempty(seg),'none',seg), ...
               strjoin(cellfun(@(s) ternary(isempty(s),'none (un-suffixed)',s), ...
                               segs, 'UniformOutput', false), ', '));
    end
end

files = files(strcmp({files.segment}, seg));

%% Sort by channel number

[~, ord] = sort([files.chan]);
files = files(ord);

if numel(unique([files.chan])) ~= numel(files)
    error('getncsfiles_NAPLab: duplicate %s channel numbers in segment ''%s''.', prefix, seg);
end

end


function out = ternary(cond, a, b)
if cond, out = a; else, out = b; end
end
