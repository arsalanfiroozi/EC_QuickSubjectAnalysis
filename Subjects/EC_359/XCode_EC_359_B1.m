%% XCode_EC_359_B1: Attention Switch preprocessing, subject EC_359, block 1
%
% For Samet and Arsalan's switch-of-attention task.
% NEURALYNX / PEGASUS (ATLAS) VERSION - raw data is one .ncs file per channel.
%
% Steps (switch each on/off under "Steps to run"):
%   0. Inspect the Neuralynx headers (cheap, do this first)
%   1. Convert the raw recording to HTK
%   2. Extract high gamma
%   3. Plot analog channels to find the stereo and push-button channels
%   4. Write StimOrder (order of the played .wav files)
%   5. Find events (align the played audio to the recorded audio)
%   6. Point evnt at the stereo mixes
%   7. Generate the out structure
%   8. Add the spatial condition (separated / colocated) to out
%
% Careful with whichdata: if you resume from a later step, set it accordingly.
%
% ---------------------------------------------------------------------------
% WHAT IS DIFFERENT FROM THE EDF SUBJECTS
%
% Only step 1 changes. Steps 2-8 read HTK and are format-agnostic, so they are
% untouched. Three Neuralynx specifics are worth knowing:
%
%   * One file per channel. CSC<n>.ncs are the neural channels, BNC<n>.ncs the
%     analog inputs (stereo audio, push button). They are written to
%     processed/B1/htkraw/Ch<n>.htk and processed/B1/analog/a<n>.htk, so the
%     HTK channel number IS the CSC/BNC number - no re-indexing.
%
%   * Acquisition segments. Pegasus starts a new file every time acquisition
%     is restarted and appends an index: CSC1.ncs, CSC1_0001.ncs, and so on.
%     Files for a segment in which nothing was written are left as 16 kB
%     header-only stubs. WHICH SET HOLDS THE DATA VARIES BY RECORDING, so it
%     is stated explicitly below with nlxopts.hassuffix / nlxopts.suffix.
%     In the folder currently at NeuralData/ec-359/original/B1 the data is in
%     the UN-SUFFIXED files (360 CSC + 16 BNC) and the 343 _0001 files are
%     stubs. Note this is the opposite of the 2026/12/04 folder, where the
%     data was in _0024 and the un-suffixed files were the stubs.
%
%   * CSC and BNC are recorded at DIFFERENT sampling rates, read from each
%     file's header rather than assumed. Measured in this recording:
%        CSC: 4000 Hz,  ADBitVolts 3.0517578125e-8, InputRange 1000 uV
%        BNC: 40000 Hz, same scaling
%     At 4000 Hz the Nyquist limit is 2000 Hz, so the high gamma band
%     (70-150 Hz) is comfortably preserved for step 2.
%     One thing to confirm with whoever configured Pegasus: the CSC headers
%     say DspHighCutFrequency 512 Hz but DSPHighCutFilterEnabled False, i.e.
%     the user-settable high cut is OFF. If nothing anti-aliased the stream
%     before it was decimated to 4000 Hz, content above 2000 Hz would fold
%     back into the band. ATLAS normally applies its own fixed anti-alias
%     filter in the subsampling chain, so this is probably fine - but it is
%     worth confirming rather than assuming, since it bears directly on
%     whether the high gamma in step 2 is real.
% ---------------------------------------------------------------------------

clc;
clear all;

%% Paths

tmp = matlab.desktop.editor.getActive;
cd(fileparts(tmp.Filename));
addpath(genpath("../../ECoGDataPipeline/"));   % shared preprocessing library
addpath(genpath("../../Functions/"));          % shared helpers for this task

%% Subject configuration

% >>> CONFIRM THIS BLOCK BEFORE RUNNING <<<
% This file is named EC_359 but the version it was adapted from was configured
% for cu-113 (and its header comment said cu-112). dpath below is built from
% thisSubjectPL / thisSubjectID, so a wrong value here silently reads or writes
% the wrong subject folder. Set it to whatever ../../../NeuralData actually
% contains for this subject.
thisSubjectPL = 'ec';   % lowercase, as in ../../../NeuralData/<pl>-<id>
thisSubjectID = 359;
subject = [thisSubjectPL '-' num2str(thisSubjectID)];
dpath = ['../../../NeuralData/' subject filesep];

% The raw .ncs files must sit in  <dpath>/original/B1/
% As currently placed there (checked 2026/12/05):
%   CSC1.ncs ... CSC360.ncs      360 files, 512284 bytes each (475 records)
%   BNC1.ncs ... BNC16.ncs        16 files, 4910656 bytes each (4688 records)
%   CSC*_0001.ncs, BNC*_0001.ncs  359 header-only stubs, ignored
%   Events_0056.nev, Events_0057.nev
%
% >>> DURATION WARNING <<<
% Those record counts give only about 60 s of data:
%   CSC  475 records x 512 /  4000 Hz = 60.8 s
%   BNC 4688 records x 512 / 40000 Hz = 60.0 s
% The file headers say TimeCreated 2026/12/05 16:04:02 and TimeClosed
% 16:41:11, so acquisition was open for 37 minutes but only 60 s of records
% were written. 56 trials cannot fit in 60 s, so this looks like a pilot or
% test run rather than the session. The 2026/12/04 folder (CSC ~13 MB, BNC
% ~127 MB, Events_0024) works out to roughly 27 minutes at these same rates,
% which is the plausible one. CONFIRM WHICH RECORDING IS EC_359 BLOCK 1
% BEFORE RUNNING STEPS 4-8.

recordingsystem = 'neuralynx';
blocks = 1;
channelinds = 1:360;          % CSC channels to process; the folder has
                              % CSC1 .. CSC360, all with data.
                              % Measured: median std 48 uV, which is sane, but
                              % CSC55, CSC93, CSC186 and CSC360 clip at the
                              % +-1000 uV rail - inspect those before including
                              % them in any analysis.
correspondingPTNs = {1:56};   % PTN indices (played trials) in each block
discarded_trials = [];

% --- Neuralynx-specific options for ConvertToHTK_NAPLab -------------------
nlxopts = struct();
nlxopts.dataprefix   = 'CSC';  % neural channels    -> htkraw/Ch<n>.htk
nlxopts.audprefix    = 'BNC';  % analog BNC inputs  -> analog/a<n>.htk
% --- WHICH FILE SET HOLDS THE DATA ---------------------------------------
% hassuffix = false  ->  the plain names:    CSC1.ncs,       BNC1.ncs
% hassuffix = true   ->  a numbered set:     CSC1_0024.ncs,  BNC1_0024.ncs
%                        with suffix saying which one (24, or '0024')
% hassuffix = []     ->  work it out, and error if more than one set has data
%
% This recording: data is in the plain names, so false. (The 2026/12/04
% folder would be hassuffix = true, suffix = 24.)
nlxopts.hassuffix    = false;
nlxopts.suffix       = [];     % only read when hassuffix is true
% -------------------------------------------------------------------------
nlxopts.audchannels  = [];     % [] = convert all BNC channels
nlxopts.scale        = 'uv';   % microvolts (ADC * ADBitVolts * 1e6)
nlxopts.maxgapfill_s = 1;      % holes up to 1 s from dropped records are
                               % zero-filled and reported; anything longer
                               % stops the conversion as a real break
% -------------------------------------------------------------------------

% Played mixes. The mono files are used for alignment.
pathPlayed = string(fullfile(pwd, '..', '..', 'Stimuli', 'mixes_clean_mono_10_29_26', 'PTN_S1'));

% Spatial condition of each PTN (index in played order, 1..56)
% PTN_B1 = Part 1 of the v1 task: speakers on the left and right of the laptop
% (Old_Design/AttentionSwitch/runExperiment.m). Check against the session notes.
separated_trials = 1:28;
colocated_trials = 29:56;

% Event finding
confidencethreshold = 0.2;
stepsize = [];
drift_trials = [];

% Trials that were PLAYED MORE THAN ONCE during the session (restarted after
% a wrong cue, an interruption, a technical problem, ...). For these trials
% NeuralFindEvent_Audio_NAPLab keeps the LAST valid play instead of the first
% match. Indices are positions in StimOrder, i.e. the played order after
% discarded_trials have been removed. Fill in from the session notes.
repeated_trials = [];
repeat_lookahead = [];      % s, largest gap between the end of one play and
                            % the start of the next (empty = 2 x stimulus length)
% Initial samples of the ANALOG recording to skip when searching for trial 1
% (initial_skip_samples, in analog samples at audf = 24000 Hz, so 24000 = 1 s).
% Pegasus writes a few partial records while acquisition settles; in this
% recording that transient runs to about 0.56 s, which is 13.5 k analog
% samples. 2000 (83 ms) would not clear it. Step 1 prints where the holes
% actually fall - set this past the last one.
ignore_t = 000;

% Out structure
outwhichdata = 'highgamma';
outdataf = 100;             % Hz
befaft = [2 0.5];           % s before / after each trial
normout = 0;

%% Steps to run

whichdata = '';             % data to start from; empty = htkraw
dataf = [];                 % fs to save HTK data at; empty = default (1000 Hz,
                            % or the original rate if it is already below that)

inspectnlx   = 1;   % cheap, headers only - leave on, it prints the rates
converttohtk = 1;   % 360 CSC + 16 BNC -> HTK. Slow. Writes ~1 GB for this
                    % 60 s block (~265 MB per recorded minute).
highgamma    = 0;   % off on purpose: no need to spend this on a 60 s pilot.
                    % Turn on once you are converting the real session.
plotanalog   = 1;   % with stereo_channels / button_channels empty this plots
                    % all 16 analog channels so you can pick them (see step 3)
makestim     = 0;
findevnt     = 0;
stereoevnt   = 0;
genout       = 0;
addspatial   = 0;

%% 0. Inspect the Neuralynx headers
% Reads headers only - no sample data - so it takes a second even though the
% block is ~8.6 GB. Run this and read the output BEFORE step 1.
%
% What to check:
%   * fs for CSC and for BNC, and that duration = nsamples / fs matches the
%     session notes. If CSC fs looks like an LFP rate, confirm the high cut is
%     well above 150 Hz, otherwise high gamma in step 2 is meaningless.
%   * ADBitVolts, so you know the HTK files really are in microvolts.
%   * InputInverted - if True, the samples are stored inverted.
%   * DataProcessingErrors.nde - non-empty means Pegasus logged dropped
%     records, which show up as gaps in step 1.

if inspectnlx
    blockpath = fullfile(dpath, 'original', ['B' num2str(blocks(1))]);
    for pfx = {nlxopts.dataprefix, nlxopts.audprefix}
        f = getncsfiles_NAPLab(blockpath, pfx{1}, resolvenlxsegment_NAPLab(nlxopts));
        if isempty(f)
            fprintf('\n%s: no files with data found in %s\n', pfx{1}, blockpath);
            continue
        end
        h = readncs_NAPLab(f(1).path, 'header');
        fprintf('\n=== %s (%d channels with data, e.g. %s) ===\n', ...
                pfx{1}, numel(f), f(1).name);
        fprintf('  channels present      : %s ... %s (n = %d)\n', ...
                num2str(f(1).chan), num2str(f(end).chan), numel(f));
        fprintf('  SamplingFrequency     : %.4f Hz\n', h.fs);
        fprintf('  records x 512 samples : %d -> %d samples -> %.2f s (%.2f min)\n', ...
                h.nrecords, h.nrecords*512, h.nrecords*512/h.fs, h.nrecords*512/h.fs/60);
        fprintf('  ADBitVolts            : %g  (x1e6 -> uV)\n', h.adbitvolts);
        if isfield(h,'InputRange'),  fprintf('  InputRange            : %g\n', h.InputRange); end
        if isfield(h,'InputInverted')
            fprintf('  InputInverted         : %d\n', h.InputInverted);
        end
        if isfield(h,'DspLowCutFrequency') && isfield(h,'DspHighCutFrequency')
            fprintf('  acquisition band      : %g - %g Hz\n', ...
                    h.DspLowCutFrequency, h.DspHighCutFrequency);
        end
        if isfield(h,'AcquisitionSystem')
            fprintf('  AcquisitionSystem     : %s\n', h.AcquisitionSystem);
        end
    end
    nde = dir(fullfile(blockpath,'*.nde'));
    for q = 1:numel(nde)
        fprintf('\n  %s: %d kB - read it, Pegasus logs dropped records here\n', ...
                nde(q).name, round(nde(q).bytes/1024));
    end
    fprintf('\n');
end

%% 1. Convert to HTK
% 360 CSC + 16 BNC channels are read, placed on a common time base from their
% record timestamps, resampled and written one at a time, so peak memory stays
% at roughly one channel rather than the whole 8.6 GB block. Expect this to
% take a while. Gaps and the time base are saved to
% processed/B1/nlxinfo_B1.mat.

if converttohtk
    ConvertToHTK_NAPLab(dpath, recordingsystem, blocks, channelinds, dataf, nlxopts);
end

%% 2. Extract high gamma
highgamma = 1
if highgamma
    HTKtoHighGamma_NAPLab(dpath, whichdata, blocks, channelinds, dataf);
end

%% 3. Find the stereo and push-button channels
% The analog HTK files are named by BNC number: BNC7 -> analog/a7.htk.
%
% Measured over a 5 s window at t = 10 s in this recording (std in uV):
%   BNC4   281.0   <- carries signal, touches the +-1000 uV rail
%   BNC5   453.2   <- carries signal, CLIPPED on 3.3% of samples
%   BNC6    70.7   <- carries signal
%   BNC7    25.5   <- carries signal
%   all others  6-10 uV, i.e. the noise floor - nothing connected
% So the stereo pair and the button are among BNC4-7. Run this step with both
% lists EMPTY first: PlotAudioChannels then plots all 16 analog channels in
% their own row and you can tell the continuous audio traces from the
% step-like button trace by eye, then fill them in below.
%
% NOTE ON CLIPPING: InputRange is 1000 uV on the BNC inputs, which is roughly
% 1 mV full scale - far too low for a line-level audio feed, hence the
% clipping on BNC4/BNC5. Onset structure survives clipping, so step 5 will
% probably still align, but raise InputRange on the BNC inputs for future
% sessions.
stereo_channels = [4];   % left/right audio, used for event alignment
button_channels = [5];   % push button
if plotanalog
    PlotAudioChannels(dpath, blocks(1), stereo_channels, button_channels);
end

%% 4. Write StimOrder

if makestim
    BuildStimOrder(dpath, blocks, pathPlayed, correspondingPTNs, discarded_trials);
end

%% 5. Find events

if findevnt
    soundpath = '';
    needhilb = [];
    checkmanually = [];
    troubleshoot = 0;
    NeuralFindEvent_Audio_NAPLab(dpath, soundpath, subject, blocks, stereo_channels, ...
        confidencethreshold, needhilb, checkmanually, troubleshoot, stepsize, drift_trials, ignore_t, ...
        repeated_trials, repeat_lookahead);
end

%% 6. Point evnt at the stereo mixes

if stereoevnt
    MakeEvntStereo(dpath, subject, blocks);
end

%% 7. Generate the out structure

if genout
    audchannels = [stereo_channels button_channels];
    NeuralGenOut_NAPLab(dpath, outwhichdata, subject, blocks, channelinds, audchannels, ...
        outdataf, befaft, 'Auditory', recordingsystem, normout);
end

%% 8. Add the spatial condition to out

if addspatial
    AddSpatialCondition(dpath, subject, blocks, outwhichdata, normout, separated_trials, colocated_trials);
end
