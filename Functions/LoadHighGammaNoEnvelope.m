function [neural_hg, fs_hg, hg_cfs] = LoadHighGammaNoEnvelope(blkdir, channels, dataf)
% [neural_hg, fs_hg, hg_cfs] = LoadHighGammaNoEnvelope(blkdir, channels, dataf)
%
% Reads <blkdir>/htkraw/Ch#.htk and runs HighGammaNoEnvelope on each channel:
% the HTKtoHighGamma_NAPLab processing without the final envelope.
%   neural_hg  [channels x samples] single, 70-150 Hz band-passed signal
%   fs_hg      output rate: min(dataf, raw fs), dataf defaults to 1000 Hz
%   hg_cfs     filterbank centre frequencies (Hz)

if ~exist('dataf', 'var') || isempty(dataf)
    dataf = 1000;
end

[raw, fs_raw] = LoadHTKChannels(fullfile(blkdir, 'htkraw'), 'Ch', channels);
fs_hg = min(dataf, fs_raw);   % HTKtoHighGamma_NAPLab never upsamples above the raw fs

% Channels are processed in chunks: one resample/FFT call per chunk is much
% faster than one per channel, and the chunk size bounds the extra memory.
chunk = 32;
neural_hg = [];
for s = 1:chunk:numel(channels)
    e = min(s + chunk - 1, numel(channels));
    [x, hg_cfs] = HighGammaNoEnvelope(raw(s:e, :), fs_raw, fs_hg);
    if isempty(neural_hg)
        neural_hg = zeros(numel(channels), size(x, 2), 'single');
    end
    neural_hg(s:e, :) = x;
    fprintf('high gamma: channels %d-%d of %d\n', s, e, numel(channels));
end
end
