%% User Inputs: Set parameters, choose what actions to take
% Standardized for Lab Use by Laura Long 06/2019

% Enter subject ID.
subject = 'subjname'; % subject name
task = 'taskname'; % task name

% Enter dpath. Should be the patient folder, containing 'original' directory.
% If empty, defaults to current directory.
dpath = ['/Users/LauraLong/Documents/Lab/ECoG Data/' subject];

% Enter recording system. Necessary for ConvertToHTK, otherwise optional.
% Options: 'tdt' 'blackrock' 'edf' 'eeg' 'newtdt'
recordingsystem = 'edf';

% Enter which data you want to start with.
% If empty, defaults to htkraw.
whichdata = '';

% Enter additional parameters.
% If empty, defaults to all blocks, all channels, and 1000 Hz.
blocks = []; % blocks to process
channelinds = []; % specify which electrodes to include (if eliminating some)
dataf = []; % desired fs to save data

% Possible data processing steps. Set to 1 to take each action.
% Will execute in order listed.
converttohtk = 0; % converts data from original format to .htk
writechnames = 0; % manually writes channel names (if they aren't already available in original file; rare)
findcleanvars = 0; % runs data checks for bad channels, referencing, filtering, etc; generates plots and allows user to pick best params
cleandata = 0; % applies data cleaning found from findcleanvars (can also input params directly without running findcleanvars)
highgamma = 0; % extracts and saves high gamma 
freqband = 0; % extracts and saves other frequency bands
makestim = 1; % finds and writes StimOrder to file; best to run one block at a time
findevnt = 1; % finds stimulus alignment where audio was recorded
findevnt_trig = 0; % finds stimulus alignment where triggers were recorded
genout = 0; % generates out structure 

% Extra params are necessary for several functions; check below! 
plotresults = 1; % if 1/true, will generate several reporting plots along the way


%%  Convert to HTK

if converttohtk % converts data from original format to .htk
    ConvertToHTK_NAPLab(dpath,recordingsystem,blocks,channelinds,dataf);
end

if writechnames % manually writes channel names; only used if names are not available (or incorrect) in original format 
    trodenames = {}; % channel name prefixes
    trodelens = []; % number of channels for each prefix
    WriteChNames_NAPLab(dpath,blocks,trodenames,trodelens);
end


%% Clean data

if findcleanvars
    cleanblock = 1;
    cleanvars = FindCleanDataVariables_NAPLab(dpath,cleanblock,task);
    v2struct(cleanvars);
end

if cleandata
    
    
    % If you didn't just find the cleanvars, ask about loading from file
    if ~findcleanvars
        dataqualityfile = dir([dpath filesep 'processed' filesep 'B' num2str(cleanblock) filesep  '*dataqualityvars.mat']);
        dataqualityfile = [dpath filesep 'processed' filesep 'B' num2str(cleanblock) filesep dataqualityfile.name];
        if exist(dataqualityfile,'file');
            loadinput = input('Load cleanvars from file for HTKtoCleanData? ');
            if loadinput
                disp('...loading cleanvars from file');
                load(dataqualityfile);
                v2struct(cleanvars);
            end
        end
    end
    
    % Clean Data!
    for i = 1:length(blocks)
        HTKtoCleanData(dpath,whichdata,blocks(i),channelinds,dataf,filters.highpassfreq,reftype,amplifiers,channels.bad,epochs,channels.iffy,normdata,plotresults);
    end
    
    % Update whichdata flag
    if isempty(whichdata)
        whichdata = 'cleaned';
    else
        whichdata = [whichdata '_cleaned'];
    end
    
end

%% Extract Frequency Bands

if highgamma
    
    HTKtoHighGamma_Laura(dpath,whichdata,blocks,channelinds,dataf);
    
    % Update whichdata flag
    if isempty(whichdata)
        whichdata = 'highgamma';
    else
        whichdata = [whichdata '_highgamma'];
    end
end

if freqband
    freqRange = [1 70];
    getenvelope = 0;
    datatag = 'lowfreq';
    
    HTKtoFreqBand(dpath,whichdata,blocks,channelinds,dataf,freqRange,getenvelope,datatag);
    
    if isempty(whichdata)
        whichdata = datatag;
    else
        whichdata = [whichdata '_' datatag];
    end
end

%% Make Stimulus Folders

if makestim
    
    % Inputs for this function only
    stimpath = '/Users/LauraLong/Documents/Lab/ECoG Data/Task_Sounds';
    trials = [1];
    portion = {[1:4 6:19 20 145:155]};
    portion = {[1:155]};
    portion = {[1:4 6:20 22:24 26 28:31 33:36  37:41 43:54 56:61 63:72 73:92 94:106 108:111 114:128 131:155]}
    %     portion = {[1 3:11 1 3:16 18:26 28 30:40 42 44 45 47:55 57 59:69 72:80 82:83 86:111 113:121 123 126:144]};
    %     portion = {5};
    %     portion = {[1:36 38:144]};
    %     portion = {[1:48 50:67 69]}; % for localizer
    portion = {};
    
    % Generate stim folders!
    makeStimFolder_Laura(dpath,blocks,stimpath,task,trials,portion);
end


%% Generate Event Structure

if findevnt
    
    % Inputs for this function only
    soundpath = ['/Users/LauraLong/Documents/Lab/ECoG Data/Task_Sounds/' task];
    audchannel = 1;
    troubleshoot = 0;
    needhilb = [1:155];
    confidencethreshold = .6
    checkmanually = [];
    %     checkmanually = find(confidencethreshold ~=.3);
    
    
    % Generate evnt structure!
    NeuralFindEvent_Hilbert(dpath,soundpath,subject,blocks,audchannel,troubleshoot,needhilb,confidencethreshold,checkmanually);
end

if findevnt_trig
    audchannel = 1;
    soundpath = ['/Users/LauraLong/Documents/Lab/ECoG Data/Task_Sounds/' task];
    troubleshoot = 0;
    evnt = NeuralFindEvent_Trigger(dpath, soundpath, subject, blocks, audchannel, troubleshoot);
end


%% Generate Out Structure

if genout
    
    % Inputs for this function only
    befaft = [2 2];
    audchannels = 1;
    specflag = 'Auditory';
    switch whichdata
        case 'htkraw'
            outdataf = 400;
        otherwise
            outdataf = 100;
    end
    
    % Generate out structure!
    NeuralGenOut_Laura(dpath, whichdata, subject, blocks, channelinds, audchannels, outdataf, befaft, specflag, recordingsystem, normout);
end

%% Notify User Script Has Finished
disp('ModifyHTK Complete');
