function [data, fs] = LoadHTKChannels(folder, prefix, channels)
% [data, fs] = LoadHTKChannels(folder, prefix, channels)
%
% Reads <folder>/<prefix><ch>.htk for each channel into a [channels x samples]
% single matrix, e.g. LoadHTKChannels('.../B1/htkraw', 'Ch', 1:256) or
% LoadHTKChannels('.../B1/analog', 'a', [7 8]). fs is the sampling rate in Hz.
% All files must share one sampling rate; if lengths differ by a few samples,
% every channel is cut to the shortest.

sigs = cell(numel(channels), 1);
fss = zeros(numel(channels), 1);
for k = 1:numel(channels)
    file = fullfile(folder, [prefix num2str(channels(k)) '.htk']);
    [~, d, f] = evalc('readhtk(file)');   % evalc silences readhtk's printout
    sigs{k} = single(d(:)');
    fss(k) = f;
end

if any(abs(fss - fss(1)) > 1e-6 * fss(1))
    error('LoadHTKChannels:fs', 'Different sampling rates in %s: %s', folder, mat2str(unique(fss)'));
end
fs = fss(1);

lens = cellfun(@numel, sigs);
if any(lens ~= lens(1))
    warning('LoadHTKChannels:length', '%s: channel lengths differ (%d to %d samples); cutting to %d.', ...
        folder, min(lens), max(lens), min(lens));
end
n = min(lens);
data = zeros(numel(channels), n, 'single');
for k = 1:numel(channels)
    data(k, :) = sigs{k}(1:n);
end
end
