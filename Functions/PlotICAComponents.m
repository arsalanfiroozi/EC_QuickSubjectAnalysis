function PlotICAComponents(ica, fs, channels, ntop, twin, titlestr)
% PlotICAComponents(ica, fs, channels, ntop, twin, titlestr)
%
% Shows the ntop components with the largest variance (output of RunFastICA).
% One row per component:
%   left    time course in the window twin = [start stop] seconds
%   middle  power spectrum (dB)
%   right   channel weights (column of the mixing matrix A)
% Each row is labelled with its rank, component number, % variance and excess
% kurtosis. Blink-like artifacts usually show up as large, sparse deflections
% (high kurtosis) with weights concentrated on a few channels.

if ~exist('ntop', 'var') || isempty(ntop), ntop = 10; end
if ~exist('twin', 'var') || isempty(twin), twin = [0 60]; end
if ~exist('titlestr', 'var'), titlestr = ''; end

T = size(ica.S, 2);
ntop = min(ntop, numel(ica.order));
s1 = max(1, round(twin(1) * fs) + 1);
s2 = min(T, round(twin(2) * fs));
t = (s1:s2) / fs;
nfft = min(T, 2^nextpow2(round(2 * fs)));   % ~2 s windows

figure('Name', ['ICA top components ' titlestr], 'Position', [50 50 1400 120 * ntop]);
tl = tiledlayout(ntop, 3, 'TileSpacing', 'compact', 'Padding', 'compact');
title(tl, sprintf('Top %d ICA components by variance  %s', ntop, titlestr), 'Interpreter', 'none');

for r = 1:ntop
    c = ica.order(r);
    label = sprintf('#%d  IC%d  %.1f%%  k=%.1f', r, c, 100 * ica.varexp(c), ica.kurt(c));

    nexttile;
    plot(t, ica.S(c, s1:s2));
    xlim([t(1) t(end)]);
    ylabel(label, 'Rotation', 0, 'HorizontalAlignment', 'right', 'FontSize', 8);
    if r == 1, title('Time course'); end
    if r < ntop, set(gca, 'XTickLabel', []); else, xlabel('Time (s)'); end

    nexttile;
    [p, f] = pwelch(double(ica.S(c, :)), hann(nfft), round(nfft / 2), nfft, fs);
    plot(f, 10 * log10(p));
    xlim([0 fs / 2]);
    if r == 1, title('Power spectrum (dB)'); end
    if r < ntop, set(gca, 'XTickLabel', []); else, xlabel('Frequency (Hz)'); end

    nexttile;
    stem(channels, ica.A(:, c), 'Marker', 'none');
    xlim([min(channels) - 0.5, max(channels) + 0.5]);
    if r == 1, title('Channel weights'); end
    if r < ntop, set(gca, 'XTickLabel', []); else, xlabel('Channel'); end
end
end
