function evnt = NeuralFindEvent_Audio_NAPLab(datapath, soundpath, subject, blocks, audchannel, confidencethreshold, applyhilbert, checkmanually, troubleshoot, stepsize, drift_trials, initial_skip_samples, repeated_trials, repeat_lookahead_sec)
% evnt = NeuralFindEvent_Audio_NAPLab(datapath, soundpath, subject, blocks, audchannel, confidencethreshold, applyhilbert, checkmanually, troubleshoot, stepsize, drift_trials, initial_skip_samples, repeated_trials, repeat_lookahead_sec)
%
% Creates evnt structure aligning .wav files to audio recorded during experiment.
%
% Inputs:
%       datapath (optional): subject folder (string)
%           datapath must contain 'Stimulus' folder containing StimOrder.mat
%           within its 'processed' subdirectory
%               eg: datapath / Processed / B# / Stimulus
%           default: current directory
%
%       soundpath: folder of task .wav files (string)
%           soundpath must contain all .wav files used in the experiment
%
%       subject: subject ID (will be used to name evnt, string)
%
%       blocks (optional): specify which blocks to process
%           format: array of integers OR cell array of block folder names
%               eg: [1:4] OR {'B1' 'B2' 'B3' 'B4'}
%           default: all blocks in datapath / original
%
%       audchannel: specify which audio channel to use for alignment
%           default: 1
%
%       confidencethreshold: correlation threshold for each stimulus
%           can either be a scalar, which will apply to all stimuli,
%           or a vector with one value for each stimulus
%           (if cell array, confidencethreshold{i} applies to block(i))
%
%       applyhilbert: indices of stimuli that should be evaluated with
%           Hilbert transform
%
%       checkmanually: indices of stimuli to adjust manually
%
%       troubleshoot: logical, if 1, pause at each step
%
%       stepsize: integer of what fraction of stimulus length to step forward
%           default: 20
%
%       drift_trials: existing input retained from original function
%
%       initial_skip_samples:
%           Number of samples to ignore at the BEGINNING OF THE RECORDING
%           when searching for the FIRST trial.
%
%           This affects trial 1 only.
%
%           Example:
%               initial_skip_samples = 10000;
%
%           The first alignment search will begin at sample 10001.
%           However, syncPosition and startTime are still reported relative
%           to the beginning of the ORIGINAL audio recording.
%
%           default: 0
%
%       repeated_trials:
%           Trials that were PLAYED MORE THAN ONCE during the session,
%           e.g. a trial that was restarted after a wrong cue, a technical
%           problem or an interruption.
%
%           The alignment below walks through the recording from left to
%           right and locks onto the FIRST segment that matches the .wav
%           above the confidence threshold. For a trial that was restarted
%           that first match is the aborted play, which is not the one that
%           should enter the analysis.
%
%           For every trial listed here the search continues past the first
%           match and the LAST play that still passes the confidence
%           threshold is the one written to evnt. The earlier plays are
%           reported, drawn in blue in the summary figure and stored in
%           evnt(i).discardedPlays, but are otherwise left out.
%
%           Indices are positions in StimOrder (the played order, i.e.
%           after discarded_trials have been removed), the same convention
%           as applyhilbert and checkmanually. Format: a vector that is
%           applied to every block, or a cell array with one vector per
%           block (repeated_trials{i} applies to blocks(i)).
%
%           Example:
%               repeated_trials = [2 17];
%
%           default: [] (every trial keeps its first match, i.e. the
%           behaviour of the original function)
%
%       repeat_lookahead_sec:
%           Only used for the trials in repeated_trials. Largest gap, in
%           seconds, that is accepted between the END of one play and the
%           START of the next one. The end of a play is measured from the
%           audio itself (the last one-second window that still matches the
%           stimulus), so a play that was stopped part way through does not
%           hide the replay that follows it. The window is reset after every
%           accepted play, so an arbitrary number of consecutive repeats is
%           followed, while a later, unrelated occurrence of the same
%           stimulus cannot be picked up.
%
%           default: [] (two stimulus durations)
%
%
% Result:
%       For each block, reads .wav files according to StimOrder
%       Finds correlation between .wav and experimentally-recorded sound
%       Finds start time of each .wav
%       Displays sync for user approval
%       Asks user whether to save evnt file


%% Deal with inputs; set up evnt/evntIndex

fprintf('\nNeuralFindEvent\n');

% Check if datapath was entered; if not, default to current directory
if ~exist('datapath','var') || isempty(datapath)
    datapath = pwd;
end

% Blocks defaults to all blocks found in processed folder
if ~exist('blocks','var') || isempty(blocks)
    blocks = getblockinds([datapath filesep 'processed' filesep]);
end

if iscell(blocks)
    blocknames = blocks;
else
    for i = 1:length(blocks)
        blocknames{i} = ['B' num2str(blocks(i))];
    end
end

if ~exist('audchannel','var') || isempty(audchannel)
    audchannel = 1;
end

if ~exist('drift_trials','var') || isempty(drift_trials)
    drift_trials = [];
end

if ~exist('troubleshoot','var') || isempty(troubleshoot)
    troubleshoot = 0;
end

if ~exist('applyhilbert','var') || isempty(applyhilbert)
    applyhilbert = [];
end

if ~exist('confidencethreshold','var') || isempty(confidencethreshold)
    confidencethreshold = 0.6;
end

if ~exist('checkmanually','var') || isempty(checkmanually)
    checkmanually = [];
end

if ~exist('stepsize','var') || isempty(stepsize)
    stepsize = 20;
end

% NEW:
% Number of samples to skip before searching for the FIRST trial
if ~exist('initial_skip_samples','var') || isempty(initial_skip_samples)
    initial_skip_samples = 0;
end

if initial_skip_samples < 0
    error('initial_skip_samples must be >= 0');
end

initial_skip_samples = round(initial_skip_samples);


% NEW:
% Trials that were played more than once; for these the LAST valid play is
% kept instead of the first one
if ~exist('repeated_trials','var') || isempty(repeated_trials)
    repeated_trials = [];
end

% NEW:
% Largest gap (s) between the end of one play and the start of the next one
if ~exist('repeat_lookahead_sec','var') || isempty(repeat_lookahead_sec)
    repeat_lookahead_sec = [];
end

if ~isempty(repeat_lookahead_sec) && ...
        (~isscalar(repeat_lookahead_sec) || repeat_lookahead_sec <= 0)
    error('repeat_lookahead_sec must be a positive scalar (seconds).');
end


%% Loop over blocks

for i = 1:length(blocknames)

    disp(['Processing ' blocknames{i} '...']);

    evnt = struct;
    evntIndex = 1;


    %% Read StimOrder from file

    StimOrderPath = [datapath filesep ...
        'processed' filesep ...
        blocknames{i} filesep ...
        'stimulus' filesep ...
        'StimOrder.mat'];

    tmp = load(StimOrderPath);

    StimOrder = tmp.StimOrder;


    %% Define audio paths

    if isvector(audchannel)

        StimPath1 = [datapath filesep ...
            'processed' filesep ...
            blocknames{i} filesep ...
            'analog' filesep ...
            'a' num2str(audchannel(1)) '.htk'];

        StimPath2 = [datapath filesep ...
            'processed' filesep ...
            blocknames{i} filesep ...
            'analog' filesep ...
            'a' num2str(audchannel(2)) '.htk'];

        StimPath1
        StimPath2

    else

        StimPath = [datapath filesep ...
            'processed' filesep ...
            blocknames{i} filesep ...
            'analog' filesep ...
            'a' num2str(audchannel) '.htk'];

    end


    %% Set up vector of confidence thresholds

    if iscell(confidencethreshold)

        thisconfidencethreshold = confidencethreshold{i};

    else

        thisconfidencethreshold = confidencethreshold;

    end


    if length(thisconfidencethreshold) == 1

        thisconfidencethreshold = repmat( ...
            thisconfidencethreshold, ...
            1, ...
            length(StimOrder));

    elseif length(thisconfidencethreshold) ~= length(StimOrder)

        error('number of confidence thresholds does not match number of stimuli');

    end


    %% Set up logicals for Hilbert transform and manual checking

    hilbertlogical = false(1,length(StimOrder));

    if iscell(applyhilbert)

        hilbertlogical(applyhilbert{i}) = true;

    else

        hilbertlogical(applyhilbert) = true;

    end


    manualchecklogical = false(1,length(StimOrder));

    if iscell(checkmanually)

        manualchecklogical(checkmanually{i}) = true;

    else

        manualchecklogical(checkmanually) = true;

    end


    %% Set up logical for trials that were played more than once

    repeatlogical = false(1,length(StimOrder));

    if iscell(repeated_trials)

        thisrepeated = repeated_trials{i};

    else

        thisrepeated = repeated_trials;

    end


    thisrepeated = thisrepeated(:)';


    if ~isempty(thisrepeated)

        if any(thisrepeated ~= round(thisrepeated)) || ...
                any(thisrepeated < 1) || ...
                any(thisrepeated > length(StimOrder))

            error(['repeated_trials must contain integers between 1 and %d ' ...
                '(number of trials in StimOrder for %s).'], ...
                length(StimOrder), blocknames{i});

        end


        repeatlogical(thisrepeated) = true;


        fprintf(['Trials played more than once (the LAST valid play is kept): ' ...
            '%s\n'], mat2str(unique(thisrepeated)));

    end


    %% Read the recorded experimental sound file

    if isvector(audchannel)

        [audioRecord1, audioRecordFreq] = readhtk(StimPath1);

        [audioRecord2, audioRecordFreq] = readhtk(StimPath2);

        audioRecord = audioRecord1 + audioRecord2;

    else

        [audioRecord, audioRecordFreq] = readhtk(StimPath);

    end


    fprintf("Audio Record Frequency: %.4f \n", audioRecordFreq);

    audioRecordFreq = input("Enter the same as TDT multiple: ");


    %% Ensure audio is a row vector

    audioRecord = audioRecord(:)';

    % NaN where nothing was matched, so the summary figure only draws the
    % segments that were actually aligned
    wholewaveform = nan(size(audioRecord));

    % earlier plays of the trials in repeated_trials (drawn in blue)
    repeatwaveform = nan(size(audioRecord));

    % where to write the trial number above each matched segment
    trialLabelTime = [];

    trialLabelNumber = [];


    %% Set up sync variables

    syncPosition = [];

    stop = size(audioRecord,2);

    lastSyncPoint = 0;

    lastLength = 0;

    goToNext = 1;

    soundIndex = 1;


    %% Compare each .wav file in StimOrder with recorded sound

    while soundIndex <= length(StimOrder)


        if soundIndex == 49
            fprintf("I am here!\n");
        end


        %% Load the next .wav file if ready

        if goToNext == 1

            % Define the new sound file address
            SoundFile = [soundpath filesep StimOrder{soundIndex}];


            % Add .wav extension if missing
            if strcmpi(SoundFile(end-2:end),'wav') == 0

                SoundFile = [SoundFile, '.wav'];

            end


            %% Debugging

            fprintf('%s\n', SoundFile);


            %% Read audio file

            if exist('audioread','file')

                SoundFile

                [w,fs_audio] = audioread(SoundFile);

            else

                [w,fs_audio] = wavread(SoundFile);

            end


            %% Resample to match recorded audio

            [upsample,downsample] = rat( ...
                audioRecordFreq/fs_audio, ...
                1e-9);

            w2 = resample(w,upsample,downsample);

            % Compare only first channel
            w2 = w2(:,1);


            goToNext = 0;

        end


        %% Plays of this stimulus found before the one that is kept
        %
        % Only ever filled for the trials listed in repeated_trials.

        discardedPlays = struct( ...
            'syncPosition', {}, ...
            'confidence', {}, ...
            'startTime', {}, ...
            'stopTime', {}, ...
            'matchedStopTime', {});


        %% Find correlation between experimental sound and WAV file

        windowSize = ceil(length(w2)/audioRecordFreq)+0.5;


        % -------------------------------------------------------------
        % NEW:
        %
        % For the FIRST trial only, shift the entire search window
        % forward by initial_skip_samples.
        %
        % Importantly, this does NOT modify audioRecord itself.
        %
        % Therefore all final positions can still be expressed relative
        % to the original recording.
        % -------------------------------------------------------------

        if soundIndex == 1

            searchOffset = initial_skip_samples;

        else

            searchOffset = 0;

        end


        % Start of search window in ORIGINAL audioRecord coordinates
        searchStart = ...
            lastSyncPoint + ...
            lastLength + ...
            searchOffset + 1;


        % End of search window
        %
        % We shift the end by the same amount so that skipping the
        % beginning does NOT shorten the normal search window.
        searchEnd = min( ...
            lastSyncPoint + ...
            lastLength + ...
            searchOffset + ...
            windowSize*audioRecordFreq, ...
            stop);


        %% Safety check

        if searchStart > stop

            error(['Search for trial %d begins after the end ' ...
                'of the recording.'], soundIndex);

        end


        if searchStart > searchEnd

            error(['Invalid search window for trial %d. ' ...
                'Check initial_skip_samples.'], soundIndex);

        end


        %% Show search offset for first trial

        if soundIndex == 1 && searchOffset > 0

            fprintf(['First trial: ignoring first %d samples ' ...
                '(%.4f seconds) of original recording.\n'], ...
                searchOffset, ...
                searchOffset/audioRecordFreq);

        end


        %% Extract search region

        audioPart = audioRecord(searchStart:searchEnd);


        %% Find cross-correlation

        c = xcorr(w2, audioPart);


        %% Find best correlation position relative to audioPart

        syncPoint = abs( ...
            length(audioPart) - ...
            find(abs(c)==max(abs(c)),1));


        %% Convert back to ORIGINAL audioRecord coordinates

        %
        % searchOffset MUST be added here.
        %
        % Example:
        %
        %   initial_skip_samples = 10000
        %
        %   xcorr finds stimulus 2500 samples into audioPart
        %
        %   reported location ~= 12500
        %
        % rather than 2500.
        %

        syncPosition = [syncPosition; ...
            syncPoint + ...
            lastSyncPoint + ...
            lastLength + ...
            searchOffset];


        %% Update sync variables

        lastSyncPoint = syncPosition(end);

        lastLength = floor(length(w2)/stepsize);


        %% Calculate confidence

        waveform = (w2-mean(w2)) / std(w2);


        tmp = audioRecord( ...
            syncPosition(end)+1 : ...
            syncPosition(end)+length(waveform));


        recordWaveform = ...
            (tmp-mean(tmp)) / std(tmp);


        %% Hilbert / normal confidence

        if hilbertlogical(soundIndex)

            confidence = corr( ...
                abs(hilbert(recordWaveform))', ...
                abs(hilbert(waveform)));


            if troubleshoot

                plot(waveform);

                hold on;

                plot(recordWaveform);

                hold off;

            end

        else

            confidence = abs( ...
                (recordWaveform*waveform) / ...
                (waveform'*waveform));


            if troubleshoot

                plot(waveform);

                hold on;

                plot(recordWaveform);

                hold off;

            end

        end


        %% Troubleshooting

        if troubleshoot

            disp(confidence);

            plot(waveform);

            hold on;

            plot(recordWaveform);

            legend('from file','from recording');

            hold off;

        end


        %% If correlation is high enough, go to next WAV

        if confidence > thisconfidencethreshold(soundIndex)


            %% Adjust manually if necessary

            if manualchecklogical(soundIndex)

                readytomoveon = 0;

                firsttry = 1;


                while ~readytomoveon


                    %% Plot current alignment

                    figure;

                    plot(waveform);

                    hold on;

                    plot(recordWaveform);

                    legend('from file','from recording');

                    title(confidence);

                    hold off;


                    %% Ask whether adjustment is needed

                    if firsttry

                        needtoadjust = input('Adjust manually? ');

                        if ~needtoadjust
                            break
                        end

                        firsttry = 0;

                    end


                    %% Select new location

                    [newSyncPoint,~] = ginput(1);


                    %% Update sync point

                    syncPosition(end) = ...
                        ceil(syncPosition(end)+newSyncPoint);


                    lastSyncPoint = syncPosition(end);


                    lastLength = ...
                        floor(length(w2)/stepsize);


                    %% Recalculate confidence

                    waveform = ...
                        (w2-mean(w2)) / std(w2);


                    tmp = audioRecord( ...
                        syncPosition(end)+1 : ...
                        syncPosition(end)+length(waveform));


                    recordWaveform = ...
                        (tmp-mean(tmp)) / std(tmp);


                    if hilbertlogical(soundIndex)

                        confidence = corr( ...
                            abs(hilbert(recordWaveform))', ...
                            abs(hilbert(waveform)));

                    else

                        confidence = abs( ...
                            (recordWaveform*waveform) / ...
                            (waveform'*waveform));

                    end


                    %% Display adjusted alignment

                    figure;

                    plot(waveform);

                    hold on;

                    plot(recordWaveform);

                    legend('from file','from recording');

                    title(confidence);

                    hold off;


                    %% Accept?

                    readytomoveon = ...
                        input('Accept and move on? ');

                end


                clear readytomoveon;

            end


            %% Troubleshooting mode

            if troubleshoot

                clear sound;

                % soundsc(recordWaveform,audioRecordFreq);

                soundsc(waveform,audioRecordFreq);

                plot(waveform);

                hold on;

                plot(recordWaveform);

                keyboard;

            end


            %% Accept alignment

            goToNext = 1;


            %% Repeated trial: keep the LAST valid play, not the first one
            %
            % The match above is the first time this .wav appears at or
            % after the current search position. If the trial was restarted
            % during the session that first match is the aborted play, so
            % for the trials in repeated_trials the search continues and the
            % last play that still passes the confidence threshold wins.

            if repeatlogical(soundIndex)


                if isempty(repeat_lookahead_sec)

                    % default: a replay has to start within two stimulus
                    % durations of the end of the previous play
                    lookaheadsamples = 2*length(w2);

                else

                    lookaheadsamples = ...
                        round(repeat_lookahead_sec*audioRecordFreq);

                end


                [lastplaySync, lastplayConfidence, discardedPlays] = ...
                    findlastplay( ...
                        audioRecord, ...
                        audioRecordFreq, ...
                        w2, ...
                        waveform, ...
                        syncPosition(end), ...
                        confidence, ...
                        thisconfidencethreshold(soundIndex), ...
                        hilbertlogical(soundIndex), ...
                        stepsize, ...
                        lookaheadsamples);


                if isempty(discardedPlays)

                    warning(['Trial %d is listed in repeated_trials, but no further ' ...
                        'play was found within %.1f s after the first one. ' ...
                        'Keeping the first match.'], ...
                        soundIndex, lookaheadsamples/audioRecordFreq);

                else

                    for repeatIndex = 1:length(discardedPlays)

                        discardedPlays(repeatIndex).startTime = ...
                            discardedPlays(repeatIndex).syncPosition / ...
                            audioRecordFreq;


                        discardedPlays(repeatIndex).stopTime = ...
                            (discardedPlays(repeatIndex).syncPosition + length(w2)) / ...
                            audioRecordFreq;


                        % how far this play actually followed the stimulus
                        % (shorter than the stimulus if it was aborted)
                        matchedLength = playextent( ...
                            audioRecord, ...
                            discardedPlays(repeatIndex).syncPosition, ...
                            waveform, ...
                            thisconfidencethreshold(soundIndex), ...
                            audioRecordFreq);


                        discardedPlays(repeatIndex).matchedStopTime = ...
                            (discardedPlays(repeatIndex).syncPosition + matchedLength) / ...
                            audioRecordFreq;


                        % draw the discarded play in blue, up to the point
                        % where it stopped following the stimulus
                        plotStart = max(1, round(discardedPlays(repeatIndex).syncPosition));

                        repeatwaveform( ...
                            plotStart : ...
                            plotStart+matchedLength-1) = waveform(1:matchedLength);


                        fprintf(['  trial %d: play %d of %d at %.3f s discarded ' ...
                            '(confidence %.3f, followed the stimulus for %.1f s ' ...
                            'of %.1f s)\n'], ...
                            soundIndex, ...
                            repeatIndex, ...
                            length(discardedPlays)+1, ...
                            discardedPlays(repeatIndex).startTime, ...
                            discardedPlays(repeatIndex).confidence, ...
                            matchedLength/audioRecordFreq, ...
                            length(w2)/audioRecordFreq);

                    end


                    %% Replace the first match with the last play

                    syncPosition(end) = lastplaySync;

                    confidence = lastplayConfidence;


                    fprintf(['  trial %d: kept play %d of %d at %.3f s ' ...
                        '(confidence %.3f)\n'], ...
                        soundIndex, ...
                        length(discardedPlays)+1, ...
                        length(discardedPlays)+1, ...
                        syncPosition(end)/audioRecordFreq, ...
                        confidence);

                end

            end


            disp(['Located sound ' ...
                num2str(soundIndex) ...
                ': Confidence ' ...
                num2str(confidence)]);


            if hilbertlogical(soundIndex)

                warning('Used Hilbert Transform');

            end


            % the next trial is searched for after the play that was kept,
            % which for a repeated trial is the LAST one
            lastSyncPoint = syncPosition(end);

            lastLength = length(w2);


            plotStart = max(1, round(lastSyncPoint));

            wholewaveform( ...
                plotStart : ...
                plotStart+length(waveform)-1) = waveform;


            % label this trial at the middle of its matched segment
            trialLabelTime(end+1) = ...
                (lastSyncPoint + length(waveform)/2) / ...
                audioRecordFreq; %#ok<AGROW>

            trialLabelNumber(end+1) = soundIndex; %#ok<AGROW>

        end


        %% Update evnt structure if syncPosition was successfully found

        if goToNext == 1


            evnt(evntIndex).name = ...
                StimOrder{soundIndex};


            evnt(evntIndex).confidence = ...
                confidence;


            % Position relative to ORIGINAL audioRecord
            evnt(evntIndex).syncPosition = ...
                round(syncPosition(end));


            % Time relative to ORIGINAL audioRecord
            evnt(evntIndex).startTime = ...
                syncPosition(end) / audioRecordFreq;


            evnt(evntIndex).stopTime = ...
                (syncPosition(end)+length(w2)) / ...
                audioRecordFreq;


            evnt(evntIndex).subject = ...
                subject;


            evnt(evntIndex).block = ...
                blocknames{i};


            evnt(evntIndex).trial = ...
                soundIndex;


            evnt(evntIndex).DataPath = ...
                datapath;


            evnt(evntIndex).StimPath = ...
                soundpath;


            % Repeated trials: how many plays of this stimulus were found,
            % and the ones that were NOT kept (empty for every other trial)
            evnt(evntIndex).isRepeatedTrial = ...
                repeatlogical(soundIndex);


            evnt(evntIndex).nPlaysFound = ...
                length(discardedPlays) + 1;


            evnt(evntIndex).discardedPlays = ...
                discardedPlays;


            %% Advance

            soundIndex = soundIndex + 1;

            evntIndex = evntIndex + 1;

        end

    end


    %% Finish block; display sync

    figure('color','w');


    wholerecord = ...
        (audioRecord-mean(audioRecord)) / ...
        std(audioRecord);


    timeaxis = (0:length(wholerecord)-1) / audioRecordFreq;


    % the recording itself, in the background
    plot(timeaxis, wholerecord, 'color', [0.75 0.75 0.75]);

    hold on;


    plotlegend = {'recording'};


    % blue: plays of a repeated trial that were found but NOT kept
    if any(~isnan(repeatwaveform))

        plot(timeaxis, repeatwaveform, 'b', 'linewidth', 1);

        plotlegend{end+1} = 'repeated trial: discarded play(s)';

    end


    % red: the play that was written to evnt
    plot(timeaxis, wholewaveform, 'r', 'linewidth', 1);

    plotlegend{end+1} = 'final match (in evnt)';


    %% Trial number above each matched segment

    labelHeight = max(wholewaveform);

    if isempty(labelHeight) || ~isfinite(labelHeight)

        labelHeight = max(abs(wholerecord));

    end


    for labelIndex = 1:length(trialLabelTime)

        text( ...
            trialLabelTime(labelIndex), ...
            labelHeight*1.05, ...
            num2str(trialLabelNumber(labelIndex)), ...
            'color', 'r', ...
            'fontsize', 8, ...
            'horizontalalignment', 'center', ...
            'verticalalignment', 'bottom', ...
            'clipping', 'on');

    end


    % leave room for the labels
    ylimits = ylim;

    ylim([ylimits(1) max(ylimits(2), labelHeight*1.25)]);


    hold off;


    xlabel('time (s)');

    ylabel('normalized amplitude');

    legend(plotlegend, 'location', 'best');


    title([subject ' ' blocknames{i} ...
        ' - grey: recording, blue: discarded repeats, red: final match'], ...
        'interpreter', 'none');


    %% Notify block is done

    disp(['Completed ' blocknames{i}]);


    %% Ask about saving

    saveevnt = input( ...
        'Save evnt for this block? ','s');


    if ~strcmpi(saveevnt,{'y', 'yes', '1'})

    else

        save( ...
            [datapath filesep ...
            'processed' filesep ...
            blocknames{i} filesep ...
            'evnt_' subject '_' blocknames{i}, '.mat'], ...
            'evnt', ...
            'thisconfidencethreshold');


        disp(['Saved to ' ...
            datapath filesep ...
            'processed' filesep ...
            blocknames{i} filesep ...
            'evnt_' subject '_' blocknames{i}, '.mat']);

    end

end


fprintf('Completed NeuralFindEvent \n');

end


%% ----------------------------------------------------------------------
%  Local functions
%  ----------------------------------------------------------------------

function [bestSync, bestConfidence, discarded] = findlastplay( ...
    audioRecord, audioRecordFreq, w2, waveform, firstSync, firstConfidence, ...
    thisthreshold, usehilbert, stepsize, lookaheadsamples)
% Look for later plays of the same stimulus and return the last one.
%
% Starts right after the play at firstSync and steps forward through the
% recording with the same window and step size as the main search. Every
% candidate that passes thisthreshold becomes the new best play, and the
% one it replaces is added to discarded. The scan stops when no further
% play starts within lookaheadsamples of the end of the play currently
% kept, or when a full stimulus no longer fits in the recording.
%
% All positions are in samples, relative to the beginning of the ORIGINAL
% recording, exactly like syncPosition in the main function.

bestSync = firstSync;

bestConfidence = firstConfidence;

discarded = struct( ...
    'syncPosition', {}, ...
    'confidence', {}, ...
    'startTime', {}, ...
    'stopTime', {}, ...
    'matchedStopTime', {});


stop = length(audioRecord);

stimLength = length(w2);


% same search window as the main loop
windowSize = ceil(stimLength/audioRecordFreq)+0.5;

searchLength = floor(windowSize*audioRecordFreq);


% same forward step as the main loop when a candidate is rejected
stepLength = max(1, floor(stimLength/stepsize));


% Start looking right after the part of the kept play that actually matches
% the stimulus.
%
% Using the nominal stimulus length here would be wrong for an aborted play:
% the replay usually starts before the aborted trial would have finished, so
% the scan would step straight over it.

keptLength = playextent( ...
    audioRecord, bestSync, waveform, thisthreshold, audioRecordFreq);

keptLength = max(keptLength, round(0.1*stimLength));


scanSyncPoint = bestSync;

scanLength = keptLength;


% the gap is measured from the end of the play that is currently kept, and
% is reset after every accepted play, so a chain of consecutive repeats is
% followed while an unrelated later occurrence is out of reach
lookaheadStart = bestSync + keptLength;


while true


    searchStart = scanSyncPoint + scanLength + 1;


    %% Stop if a full stimulus no longer fits in the recording

    if searchStart + stimLength - 1 > stop

        break

    end


    %% Stop once the search has moved past the allowed gap

    if searchStart - lookaheadStart > lookaheadsamples

        break

    end


    searchEnd = min(searchStart + searchLength - 1, stop);


    audioPart = audioRecord(searchStart:searchEnd);


    if length(audioPart) < 2

        break

    end


    %% Same cross-correlation as the main search

    c = xcorr(w2, audioPart);


    syncPoint = abs( ...
        length(audioPart) - ...
        find(abs(c)==max(abs(c)),1));


    candidateSync = syncPoint + scanSyncPoint + scanLength;


    [candidateConfidence, inrange] = playconfidence( ...
        audioRecord, candidateSync, waveform, usehilbert);


    if inrange && candidateConfidence > thisthreshold


        %% A later play: the one kept so far was not the last

        discarded(end+1).syncPosition = bestSync; %#ok<AGROW>

        discarded(end).confidence = bestConfidence;


        bestSync = candidateSync;

        bestConfidence = candidateConfidence;


        keptLength = playextent( ...
            audioRecord, bestSync, waveform, thisthreshold, audioRecordFreq);

        keptLength = max(keptLength, round(0.1*stimLength));


        scanSyncPoint = candidateSync;

        scanLength = keptLength;

        lookaheadStart = candidateSync + keptLength;


    else


        %% Step forward and keep looking

        scanSyncPoint = candidateSync;

        scanLength = stepLength;


    end


end

end


function keptLength = playextent( ...
    audioRecord, syncPos, waveform, thisthreshold, audioRecordFreq)
% Length (samples) of the play at syncPos that actually matches the stimulus.
%
% The stimulus is cut into one-second windows and each window is correlated
% with the corresponding window of the recording. The play is taken to end at
% the last window that still correlates above thisthreshold.
%
% For a complete play this returns the full stimulus length. For a play that
% was aborted part way through it returns the point at which the audio stops
% following the stimulus, which is where the search for the next play has to
% start.

stimLength = length(waveform);

windowLength = max(1, round(audioRecordFreq));

nWindows = floor(stimLength/windowLength);


if nWindows < 1

    keptLength = stimLength;

    return

end


startIndex = round(syncPos) + 1;

lastGoodWindow = 0;


for windowIndex = 1:nWindows


    recordStart = startIndex + (windowIndex-1)*windowLength;

    recordStop = startIndex + windowIndex*windowLength - 1;


    if recordStop > length(audioRecord)

        break

    end


    recordWindow = audioRecord(recordStart:recordStop);

    stimWindow = waveform((windowIndex-1)*windowLength+1 : windowIndex*windowLength);


    if std(recordWindow) == 0 || std(stimWindow) == 0

        continue

    end


    recordWindow = (recordWindow(:) - mean(recordWindow)) / std(recordWindow);

    stimWindow = (stimWindow(:) - mean(stimWindow)) / std(stimWindow);


    windowCorrelation = abs( ...
        (recordWindow' * stimWindow) / (length(stimWindow)-1));


    if windowCorrelation > thisthreshold

        lastGoodWindow = windowIndex;

    end


end


if lastGoodWindow == nWindows

    % the whole stimulus matched: use its full length
    keptLength = stimLength;

else

    keptLength = max(windowLength, lastGoodWindow*windowLength);

end

end


function [confidence, inrange] = playconfidence( ...
    audioRecord, syncPos, waveform, usehilbert)
% Confidence of the alignment of waveform at syncPos, computed exactly as
% in the main loop, but returning inrange = false instead of erroring when
% the stimulus would run past the end of the recording.

confidence = 0;

inrange = false;


startIndex = round(syncPos) + 1;

stopIndex = startIndex + length(waveform) - 1;


if startIndex < 1 || stopIndex > length(audioRecord)

    return

end


tmp = audioRecord(startIndex:stopIndex);


if std(tmp) == 0

    return

end


recordWaveform = (tmp-mean(tmp)) / std(tmp);


if usehilbert

    confidence = corr( ...
        abs(hilbert(recordWaveform))', ...
        abs(hilbert(waveform)));

else

    confidence = abs( ...
        (recordWaveform*waveform) / ...
        (waveform'*waveform));

end


inrange = true;

end