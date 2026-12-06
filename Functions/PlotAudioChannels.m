function stero_tmp = PlotAudioChannels(dpath, block, stereo_channels, button_channels)
% PlotAudioChannels(dpath, block, stereo_channels, button_channels)
%
% Plots the recorded analog channels of one block so you can tell which
% channels carry the stereo audio (left/right) and which carry the push button.
%   top:    stereo channels, mean-removed and normalized
%   bottom: push-button channels, |normalized|
%
% If both channel lists are empty, every analog channel is plotted in its own
% row instead, which helps on a new subject before the channels are known.

analogdir = fullfile(dpath, 'processed', ['B' num2str(block)], 'analog');
readch = @(ch) normch(readhtk(fullfile(analogdir, ['a' num2str(ch) '.htk'])));

files = dir(fullfile(analogdir, 'a*.htk'));
fprintf('B%d: %d analog channels in %s\n', block, numel(files), analogdir);

if isempty(stereo_channels) && isempty(button_channels)
    chans = sort(cellfun(@(n) sscanf(n, 'a%d.htk'), {files.name}));
    figure('Name', sprintf('B%d analog channels', block));
    ax = gobjects(numel(chans), 1);
    for k = 1:numel(chans)
        ax(k) = subplot(numel(chans), 1, k);
        plot(readch(chans(k)));
        ylabel(sprintf('a%d', chans(k)));
    end
    linkaxes(ax, 'x');
    return
end

figure('Name', sprintf('B%d stereo / push-button channels', block));

ax1 = subplot(2,1,1);
hold on
stero_tmp = [];
for ch = stereo_channels
    stero_tmp = [stero_tmp; readhtk(fullfile(analogdir, ['a' num2str(ch) '.htk']))];
    % plot(normalize(readch(ch), 'zscore', 'robust'));
    plot(readch(ch));
end
title('Stereo audio channels');
legend(arrayfun(@(c) sprintf('a%d', c), stereo_channels, 'UniformOutput', false));

ax2 = subplot(2,1,2);
hold on
for ch = button_channels
    plot(abs(readch(ch)));
end
title('Push-button channels');
legend(arrayfun(@(c) sprintf('a%d', c), button_channels, 'UniformOutput', false));

linkaxes([ax1, ax2], 'xy');
end

function d = normch(d)
d = d - mean(d);
d = d / max(d);
end
