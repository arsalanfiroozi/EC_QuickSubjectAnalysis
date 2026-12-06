function [dhg, cfs] = HighGammaNoEnvelope(d, infs, outfs)
% [dhg, cfs] = HighGammaNoEnvelope(d, infs, outfs)
%
% Same processing as EcogExtractHighGamma (used by HTKtoHighGamma_NAPLab),
% except the envelope is NOT taken:
%   1. resample to 400 Hz
%   2. notch out 60 Hz and its harmonics (same FIR filters, zero-phase)
%   3. Gaussian filterbank, 70-150 Hz (same bands as
%      CUprocessingHilbertTransform_filterbankGUI)
%   4. instead of mean(abs(.)) over bands: mean of the band-passed signals
%      (real part of each band's analytic signal), i.e. the 70-150 Hz waveform
%   5. resample to outfs
%
% d: [channels x samples], infs/outfs in Hz. cfs: filterbank centre frequencies.
%
% Speed: steps 2-4 are all linear filters, so they are applied together as one
% frequency response in a single FFT / inverse FFT per channel:
%   - filtfilt with an FIR filter b is the same as multiplying the spectrum by
%     |B(f)|^2 (zero phase), apart from the first/last ~2.5 s (filter length),
%     where filtfilt pads the edges and this wraps around;
%   - the mean over bands of real(ifft(X.*H_f.*h)) equals
%     real(ifft(X.*mean_f(H_f).*h)), so the 8 bands need one inverse FFT.
% This is ~30x faster than filtering band by band and gives the same signal
% away from the edges.

defaultfs = 400;    % Hz
freqRange = [70 150];

d = double(d);
fs = infs;
if infs ~= defaultfs
    d = resample(d', defaultfs, infs)';
    fs = defaultfs;
end

T = size(d, 2);
[Hall, cfs] = combined_response(T, fs, freqRange);

dhg = real(ifft(fft(d, [], 2) .* Hall, [], 2));   % all channels at once

dhg = resample(dhg', outfs, fs)';
end

function [Hall, cfs] = combined_response(T, fs, freqRange)
% Frequency response (1 x T FFT bins) of: notches * mean over bands of the
% Gaussian band-pass * one-sided analytic weighting h. Cached for repeated
% calls with the same length (every channel of a block).
persistent cache
if ~isempty(cache) && cache.T == T && cache.fs == fs && isequal(cache.freqRange, freqRange)
    Hall = cache.Hall;
    cfs = cache.cfs;
    return
end

% 60 Hz notch and harmonics, as in EcogExtractHighGamma, applied with filtfilt -> |B|^2
Hnotch = ones(1, T);
notchFreq = 60;
while notchFreq < fs/2
    b = fir2(1000, [0 notchFreq-1 notchFreq-.5 notchFreq+.5 notchFreq+1 fs/2]/(fs/2), [1 1 0 0 1 1]);
    Hnotch = Hnotch .* abs(fft(b, T)).^2;
    notchFreq = notchFreq + 60;
end

% Gaussian filterbank, as in CUprocessingHilbertTransform_filterbankGUI
a = [log10(.39); .5];
f0 = 0.018;
octspace = 1/7;
minf = freqRange(1);
maxf = freqRange(2);
maxfo = log2(maxf/f0);
cfs = f0;
sigma_f = 10^(a(1)+a(2)*log10(cfs(end)));
while log2(cfs(end)/f0) < maxfo
    cfo = log2(cfs(end)/f0) + octspace;
    if cfs(end) < 4
        cfs = [cfs cfs(end)+sigma_f]; %#ok<AGROW>
    else
        cfs = [cfs f0*(2^(cfo))]; %#ok<AGROW>
    end
    sigma_f = 10^(a(1)+a(2)*log10(cfs(end)));
end
cfs = cfs(cfs >= minf & cfs <= maxf);
npbs = length(cfs);
sigma_fs = (10.^([ones(length(cfs),1) log10(cfs')]*a))';
badfs = [find(cfs>340 & cfs<480) find(cfs>720 & cfs<890)];
sigma_fs = sigma_fs(setdiff(1:npbs, badfs));
cfs = cfs(setdiff(1:npbs, badfs));
npbs = length(cfs);
sds = sigma_fs.*sqrt(2);

freqs = (0:floor(T/2)).*(fs/T);
nfreqs = length(freqs);
h = zeros(1, T);
if 2*fix(T/2) == T
    h([1 T/2+1]) = 1;
    h(2:T/2) = 2;
else
    h(1) = 1; h(2:(T+1)/2) = 2;
end

Hbank = zeros(1, T);
for f = 1:npbs
    H = zeros(1, T);
    k = freqs - cfs(f);
    H(1:nfreqs) = exp((-0.5).*((k./sds(f)).^2));
    H(nfreqs+1:end) = fliplr(H(2:ceil(T/2)));
    H(1) = 0;
    Hbank = Hbank + H.*h;
end
Hbank = Hbank / npbs;

Hall = Hnotch .* Hbank;
cache = struct('T', T, 'fs', fs, 'freqRange', freqRange, 'Hall', Hall, 'cfs', cfs);
end
