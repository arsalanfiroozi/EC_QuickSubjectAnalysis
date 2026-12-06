function ConvertToHTK_NAPLab(datapath, datatype, blocks, channels, dataf, nlxopts)
%   ConvertToHTK_NAPLab(datapath, datatype, blocks, channels, dataf)
%       Converts ECoG data of various formats to standard HTK format.
%
% Inputs:
%       datapath (optional): subject folder
%           datapath must contain raw data in an 'original' subdirectory
%               eg: datapath / original <- contains raw ECoG
%           default: current directory
%       datatype: specify data format
%           options: 'blackrock' 'edf' 'gtec' 'neuralynx' 'ripple' 'tdt1/2/3'
%       blocks (optional): specify which blocks to process
%           format: array of integers OR cell array of block folder names
%               eg: [1:4] OR {'B1' 'B2' 'B3' 'B4'}
%           default: all blocks in datapath / original
%       channels (optional): specify which channels to process
%           format: array of integers
%           default: to all channels in each block
%       dataf (optional): specify desired data fs
%           default: 1000Hz UNLESS original fs is less than 1000, 
%               in which case it is not resampled
%       nlxopts (optional): options for datatype 'neuralynx' only; ignored
%           otherwise. Struct, any field may be omitted:
%               .dataprefix     file-name prefix of the neural channels
%                               default 'CSC'
%               .audprefix      file-name prefix of the analog channels
%                               default 'BNC'
%               .hassuffix      do the data files carry a _NNNN suffix?
%                                 false -> the plain names, CSC1.ncs
%                                 true  -> a numbered set, CSC1_0024.ncs,
%                                          and .suffix says which
%                               Overrides .segment when set. default [] =
%                               not stated, fall back to .segment
%               .suffix         the suffix to use when .hassuffix is true,
%                               as a number (24) or a string ('0024').
%                               Ignored when .hassuffix is false
%               .segment        lower-level form of the same choice: 24 or
%                               '0024' for a numbered set, 'none' for the
%                               plain names, [] to work it out and error if
%                               more than one set holds data. default []
%               .audchannels    which analog channels to convert
%                               default [] = all of them
%               .scale          units written to HTK: 'uv' (default),
%                               'volts' or 'adc'
%               .maxgapfill_s   longest hole in the record stream that is
%                               zero-filled rather than treated as a break
%                               in the recording. default 1 s
%
% Result:
%       Creates 'processed' directory in patient file.
%       Creates directories for each block.
%       Reads and resamples audio and ECoG data from datapath/original directory.
%       Creates .htk files for each audio and ECoG channel within block file.
%
%       Resulting file structure:
%           Data: datapath / processed / B# / htkraw / Ch#.htk
%           Audio: datapath / processed / B# / audio / Ch#.htk
%       For 'neuralynx' also:
%           datapath / processed / B# / nlxinfo_B#.mat
%               time base (t0, duration), original and written sampling
%               rates, file list, header of a representative channel, and the
%               sample ranges that were zero-filled because records were
%               missing. Check gaps_data_s / gaps_aud_s before trusting the
%               timing of any trial that overlaps them.
%
%
% Written: 10/2015 by Laura Long
% Last Updated: 06/10/2019 by Laura
% Corrected writehtk block for audio- previously was rewriting a1 each
% channel; added input order to help comments
% Updated: 11/19/2015 by Laura: Added new way of processing blocks (generate blocknames cell array before loop)
% Updated: 11/28/2015 by Laura: Added option to input blocks as cell; started to look at James's edits from last week, need to incorporate them officially and adjust comments
% Updated 12/03/2015 by Laura
% Added James's memory updates: clearing vars, resample as matrix rather than loop
% Added option to loop over TDT channels, rather than the previous hack!
% Added info about inputs to comments
% Updated 9/1/2017 by Laura
% Changed resample mechanisms- now defaults to 1k data 24k audio unless the original sampling rate is lower than desired
% Now all resamples use rat to find factors directly (including TDT, no factor, just calculated directly from desired fs)
% Added option to visualize channels before selecting aud/trig for EDF
% Added option to use WriteChNames_Laura if chnames were not extracted
% Updated 06/10/2019 by Laura
% Standardizing for inclusion in lab-wide package
%
% NOTE: do not modify this function if you are not Laura, for any changes you need to talk to her (nima)

%% Deal with inputs

fprintf('\nConvertToHTK\n');

% Set up original and processed directories

% Check if datapath was entered; if not, default to current directory
if ~exist('datapath','var') || isempty(datapath)
    datapath = pwd; % if not specified, default to the current directory
end

% Define original and destination paths from datapath
origpath = [datapath filesep 'original' filesep]
destpath = [datapath filesep 'processed' filesep];

% Throw error if origpath isn't already there
if ~exist(origpath,'dir')
    error('original folder cannot be found; check datapath');
end

% Create processed file if not already present
if ~exist(destpath,'dir')
    disp('Making processed directory')
    mkdir(destpath);
end

% Set parameter defaults
% Data sampling rate defaults to 1000 and audio sampling rate defaults to 24k
if ~exist('dataf','var') || isempty(dataf) % sampling frequency default to 1000
    dataf = 1000;
end
if ~exist('audf','var') || isempty(audf) % sampling frequency default to 24k
    audf = 24000;
end

% Neuralynx-only options (ignored for every other datatype)
if ~exist('nlxopts','var') || isempty(nlxopts)
    nlxopts = struct();
end
nlxdefaults = struct('dataprefix','CSC', 'audprefix','BNC', 'segment',[], ...
                     'hassuffix',[], 'suffix',[], ...
                     'audchannels',[], 'scale','uv', 'maxgapfill_s',1);
for fn = fieldnames(nlxdefaults)'
    if ~isfield(nlxopts, fn{1}) || isempty(nlxopts.(fn{1}))
        nlxopts.(fn{1}) = nlxdefaults.(fn{1});
    end
end

% hassuffix / suffix are the plain way of saying where the data files are.
% When hassuffix is set it decides and nlxopts.segment is derived from it;
% the same resolver is used by the inspection step in the XCode scripts so
% the two cannot end up looking at different file sets.
nlxopts.segment = resolvenlxsegment_NAPLab(nlxopts);

% Blocks defaults to all blocks found in the original folder; populate blocknames
if ~exist('blocks','var') || isempty(blocks) % blocks default to all
    blocks = getblockinds(origpath); %getblockinds finds vector of block numbers from datapath/original/
end
if iscell(blocks) % If blocks input is matrix, turn it into a cell array
    blocknames = blocks;
else
    for i = 1:length(blocks)
        blocknames{i} = ['B' num2str(blocks(i))];
    end
end

% Channels defaults to all channels found in the first block folder
if ~exist('channels','var') || isempty(channels) % channels default to all
    switch datatype
        case {'tdt1' 'tdt3'}
            tdtchannels = 0;
        case 'gtec'
            channels = 1:63;
        case 'neuralynx'
            channels = []; % resolved from the .ncs files present, in the case below
        otherwise
            channels = getchannelinds([origpath num2str(blocknames{1})],datatype);
    end
else
    tdtchannels = channels; % hack for TDT for right now- when i figure out how to do the channels individually i'll fix it
end


%% Loop over blocks, reading files and creating new directories for each one
for i = 1:length(blocknames)
    
    % Generate block name, make directories
    disp(['Processing ' blocknames{i} '...']);
    
    % Check whether this block folder already exists; if so, double-check user wants to continue and overwrite
    if exist([destpath, blocknames{i}],'dir')
        processblock = input('This block folder already exists. Overwrite it? ','s');
        if ~strcmpi(processblock,{'y', 'yes', '1'})
            disp('To avoid overwrite, revise block list and rerun');
            break
        end
    end
    
    % Make htkraw directory
    mkdir([destpath, blocknames{i}, filesep, 'htkraw']);

    % Formats that stream channel by channel (Neuralynx) write their HTK
    % inside the case below; these flags skip the shared bulk write.
    htkwritten_data = 0;
    htkwritten_aud  = 0;
    
    % Check datatype!!! Extract data and set sampling factors accordingly
    switch lower(datatype)
        case 'tdt3'
            
            % Read all .sev files in the block folder
            disp('...loading .sev files');
            
            for j = 1:length(tdtchannels)
                
                % Read the data
                rawdata = SEV2mat([origpath blocknames{i}],'CHANNEL',tdtchannels(j),'VERBOSE',0); % extract data from .sev files in that block
                
                % On the first pass, ID which fields are data vs audio
                if j == 1
                    allfields = fields(rawdata);
                    disp(allfields);
                    datafields = input('Which fields are data? ');
                    datafields = allfields(datafields);
                    audfields = input('Which fields are audio? ');
                    audfields = allfields(audfields);
                end
                
                % Pull out unfiltered ECoG channel and fs for all data fields (each field is an entry in cell array)
                for k = 1:length(datafields)
                    datafield = datafields{k};
                    if isfield(rawdata,datafield) && isfield(rawdata.(datafield),'data');
                        data{k}(j,:) = double(rawdata.(datafield).data); % raw data
                        fs_data(k,j) = double(rawdata.(datafield).fs); % ECoG fs
                    end
                end
                
                % Repeat for audio
                for k = 1:length(audfields)
                    audfield = audfields{k};
                    if isfield(rawdata,audfield) && isfield(rawdata.(audfield),'data')
                        aud{k}(j,:) = double(rawdata.(audfield).data);
                        fs_aud(k,j) = double(rawdata.(audfield).fs);
                    end
                end
                
                clear rawdata;
            end
            
            % Now concatenate the cells together
            datacell = data; data = [];
            for j = 1:length(datacell)
                data = cat(1,data,datacell{j});
            end
            fs_data = unique(fs_data);
            fs_data(fs_data==0) = [];
            if length(fs_data)>1
                disp(fs_data); error('Multiple fs_datas');
            end
            if size(data,1) > length(channels)
                channels = 1:size(data,1);
            end
            
            audcell = aud; aud = [];
            for j = 1:length(audcell)
                aud = cat(1,aud,audcell{j});
            end
            fs_aud = unique(fs_aud);
            if length(fs_aud)>1
                disp(fs_aud); error('Multiple fs_auds');
            end
            
        case 'tdt_arsalansamet'
            
            disp('...loading .tev files');
            
            rawdata = TDTbin2mat_Gavin([origpath blocknames{i}]);
            
            rawAud = double(rawdata.streams.Wav5.data);
            
            fs_aud = double(rawdata.streams.Wav5.fs);

            rawNeu = double(rawdata.streams.Raw1.data);

            if isfield(rawdata.streams, 'Raw2')
                proNeu = double(rawdata.streams.Raw2.data);
            else
                proNeu = [];
            end
            
            fs_data = double(rawdata.streams.Raw2.fs);
            
            warning("Ignoring channels 257 - 512...");
            % if isfield(rawdata.streams,'RwN2')
            % 
            %     try
            %         rawNeu = cat(1, rawNeu, double(rawdata.streams.RwN2.data));
            %     catch
            %         rawNeu = cat(1, rawNeu, double(rawdata.streams.RwN2.data(:, 1:length(rawNeu))));
            %     end
            % 
            %     if isfield(rawdata.streams,'PrN2')
            % 
            %         try
            %             proNeu = cat(1, proNeu, double(rawdata.streams.PrN2.data));
            %         catch
            %             proNeu = cat(1, proNeu, double(rawdata.streams.PrN2.data(:, 1:length(proNeu))));
            %         end
            % 
            %     end
            % 
            % end            
            
            % Merge the raw and processed version of the audio channels
            % try 
            %     aud = cat(1, rawAud, proAud);
            % catch
            %     aud = cat(1, rawAud, proAud(:, 1:length(rawAud)));
            % end
            % clearvars rawAud proAud;
            aud = rawAud;
            clearvars rawAud;
            
            % Merge the raw and processed version of the neural data
            try
                data = cat(1, rawNeu, proNeu);
            catch
                data = cat(1, rawNeu, proNeu(:, 1:length(rawNeu)));
            end
            clearvars rawNew proNeu;
            % Channel names: TDT files carry no electrode labels (unlike EDF /
            % Ripple / Blackrock), so name each channel after the HTK file it
            % will be written to, Ch1 ... ChN with N = number of data rows.
            % Keeps allchnames_B#.mat index-aligned with htkraw/Ch#.htk and
            % skips the interactive WriteChNames prompt.
            nchnames = size(data,1);
            if exist('channels','var') && ~isempty(channels)
                nchnames = max(nchnames, max(channels)); % cover requested indices
            end
            chnames = arrayfun(@(k) ['Ch' num2str(k)], 1:nchnames, ...
                               'UniformOutput', false);

            if isfield(rawdata.streams,'EEG2')

            end
            
            clear rawdata;

        case 'tdt2'
            
            disp('...loading .tev files');
            
            rawdata = TDTbin2mat_Gavin([origpath blocknames{i}]);
            
            rawAud = double(rawdata.streams.RawA.data);
            proAud = double(rawdata.streams.ProA.data);
            
            fs_aud = double(rawdata.streams.RawA.fs);
            
%             fprintf("Warning! CHANGE CODE!\n");
            
%             rawNeu = zeros(size(rawAud));
%             proNeu = zeros(size(rawAud));
%             
%             fs_data = fs_aud;
            
            rawNeu = double(rawdata.streams.RwN1.data);

            if isfield(rawdata.streams, 'PrN1')
                proNeu = double(rawdata.streams.PrN1.data);
            else
                proNeu = [];
            end
            
            fs_data = double(rawdata.streams.RwN1.fs);
            
            warning("Ignoring channels 257 - 512...");
            % if isfield(rawdata.streams,'RwN2')
            % 
            %     try
            %         rawNeu = cat(1, rawNeu, double(rawdata.streams.RwN2.data));
            %     catch
            %         rawNeu = cat(1, rawNeu, double(rawdata.streams.RwN2.data(:, 1:length(rawNeu))));
            %     end
            % 
            %     if isfield(rawdata.streams,'PrN2')
            % 
            %         try
            %             proNeu = cat(1, proNeu, double(rawdata.streams.PrN2.data));
            %         catch
            %             proNeu = cat(1, proNeu, double(rawdata.streams.PrN2.data(:, 1:length(proNeu))));
            %         end
            % 
            %     end
            % 
            % end            
            
            % Merge the raw and processed version of the audio channels
            try 
                aud = cat(1, rawAud, proAud);
            catch
                aud = cat(1, rawAud, proAud(:, 1:length(rawAud)));
            end
            clearvars rawAud proAud;
            
            % Merge the raw and processed version of the neural data
            try
                data = cat(1, rawNeu, proNeu);
            catch
                data = cat(1, rawNeu, proNeu(:, 1:length(rawNeu)));
            end
            clearvars rawNew proNeu;

            if isfield(rawdata.streams,'EEG2')

            end
            
            clear rawdata;
            
        case 'tdt1'
            % Read all .sev files in the block folder
            disp('...loading .sev files');
            
            if tdtchannels == channels % if tdtchannels is the same as input channels, then do it in a loop
                
                for j = 1:length(tdtchannels)
                    rawdata = SEV2mat([origpath blocknames{i}],'CHANNEL',tdtchannels(j),'VERBOSE',0); % extract data from .sev files in that block
                    
                    % Pull out unfiltered ECoG channel and fs
                    data(j,:) = double(rawdata.xWav.data); % raw data
                    fs_data = double(rawdata.xWav.fs); % ECoG fs
                    
                    % Pull out audio channel and fs, if it exists for this channel index
                    if isfield(rawdata,'Aud_') && isfield(rawdata.Aud_,'data')
                        aud(j,:) = double(rawdata.Aud_.data);
                        fs_aud = double(rawdata.Aud_.fs);
                    elseif isfield(rawdata,'Aud1') && isfield(rawdata.Aud1,'data')
                        aud(j,:) = double(rawdata.Aud1.data);
                        fs_aud = double(rawdata.Aud1.fs);
                    elseif isfield(rawdata,'xWv2') && isfield(rawdata.xWv2,'data')
                        aud(j,:) = double(rawdata.xWv2.data);
                        fs_aud = double(rawdata.xWv2.fs);
                    elseif ~isfield(rawdata,'Aud_') && ~isfield(rawdata,'Aud1') && ~isfield(rawdata,'xWv2')
                        error('Cannot find ''Aud_'' or ''Aud1''. Check original file for auditory data.');
                    end
                    
                    clear rawdata;
                end
                
            elseif tdtchannels == 0 % otherwise, if the flag is 0, do all channels at the same time
                
                rawdata = SEV2mat([origpath blocknames{i}],'CHANNEL',tdtchannels,'VERBOSE',0); % extract data from .sev files in that block
                
                % Pull out unfiltered ECoG channel, ECoGfs, audio, audiofs
                if isfield(rawdata,'xWav')
                    data = double(rawdata.xWav.data); % raw data
                    fs_data = double(rawdata.xWav.fs); % ECoG fs
                elseif isfield(rawdata,'ECoG') % or pull filtered, only if xWav doesn't exist (added by Laura 04/26/17 in response to 044_LIJ118, which has only ECoG)
                    data = double(rawdata.ECoG.data); % raw data
                    fs_data = double(rawdata.ECoG.fs); % ECoG fs
                else
                    error('No data field found in rawdata.')
                end
                channels = 1:size(data,1); % if you read all the data, channels should be 1:num channels
                
                if isfield(rawdata,'Aud_')
                    aud = double(rawdata.Aud_.data);
                    fs_aud = double(rawdata.Aud_.fs);
                elseif isfield(rawdata,'Aud1')
                    aud = double(rawdata.Aud1.data);
                    fs_aud = double(rawdata.Aud1.fs);
                elseif isfield(rawdata,'xWv2');
                    aud = double(rawdata.xWv2.data);
                    fs_aud = double(rawdata.xWv2.fs);
                else
                    error('Cannot find ''Aud_'' or ''Aud1''. Check original file for auditory data.');
                end
                
                clear rawdata;
            end
            
            
        case 'edf'
            
            % If data.mat is already saved, ask whether to load that instead of original files
            if exist([origpath blocknames{i} filesep 'data.mat'],'file')
                loadfromdata = input('Load from data.mat? ');
            else
                loadfromdata = 0;
            end
            
            if loadfromdata
                disp('Loading from data.mat.');
                load([origpath blocknames{i} filesep 'data.mat']); % load data
                
                % Get fs for each var if they don't exist
                if ~exist('fs_data','var'), fs_data = input('What is fs_data? '); end % data
                if exist('aud','var') && ~exist('fs_aud','var'), fs_aud = input('What is fs_aud? '); end % aud
                if exist('trig','var') && ~exist('fs_trig','var'), fs_trig = input('What is fs_trig? '); end % trig
                
            else % Otherwise make from scratch
                
                % Read the datafile
                datafile = dir([origpath blocknames{i} filesep '*.edf']);
                if length(datafile) > 1
                    error('Multiple .edf files. Please align and save as data.mat.');
                end
                datafile = datafile.name;
                [hdr, record] = edfread([origpath blocknames{i} filesep datafile]);
                
                if isfield(hdr,'label')
                    for j = 1:length(hdr.label)
                        disp([num2str(j) hdr.label(j)]);
                    end
                end
                
                % Define data
                datach = input('Which channels are data? ');
                data = record(datach,:);
                try allfs_data = hdr.samples(datach);
                    allfs_data = unique(allfs_data);
                    if length(allfs_data) == 1
                        fs_data = allfs_data/hdr.duration;
                    else
                        error('Multiple fs for data channels');
                    end
                catch
                    fs_data = input('What is fs_data? ');
                end
                
                % Confirm fs_data here
                fprintf("Data dimensions: ");
                disp(size(data));
                fprintf("Using fs_data: %.1f\n", fs_data);
                fs_data_ok = input('OK with fs_data? ');
                if ~fs_data_ok

                    fs_data = input('Enter preferred fs_data: ');

                end

                chnames = hdr.label(datach);
                
                % Option of seeing channels to determine
                visualizetrig = input('Visualize channels to find trigger / audio? ');
                if visualizetrig
                    vischan = input('Which channels do you want to see? ');
                    figure;
                    for cnt = 1:length(vischan)
                        subplot(length(vischan),1,cnt)
                        plot(record(vischan(cnt),:));
                        title(num2str(vischan(cnt)));
                    end
                end
                
                % Define aud and/or trig
                trigoraud = input('Enter 1 for audio, 2 for trigger, or 3 for both: ');
                
                % Get audio if applicable
                if trigoraud == 1 || trigoraud == 3
                    audch = input('Which channels are audio? ');
                    aud = record(audch,:);
                    try allfs_aud = hdr.samples(audch);
                        allfs_aud = unique(allfs_aud);
                        if length(allfs_aud) == 1
                            fs_aud = allfs_aud/hdr.duration;
                        else
                            error('Multiple fs for aud channels');
                        end
                    catch
                        fs_aud = input('What is fs_aud? ');
                    end
                end
                
                % Get trigger if applicable
                if trigoraud == 2 || trigoraud == 3
                    trigch = input('Which channels are trigger? ');
                    trig = record(trigch,:);
                    try allfs_trig = hdr.samples(trigch);
                        allfs_trig = unique(allfs_trig);
                        if length(allfs_trig) == 1
                            fs_trig = allfs_trig/hdr.duration;
                        else
                            error('Multiple fs for data channels');
                        end
                    catch
                        fs_trig = input('What is fs_trig? ');
                    end
                end
                
                % Save data
                disp('...saving data.mat');
                switch trigoraud
                    case 1
                        save([origpath blocknames{i} filesep 'data.mat'],'data','fs_data','chnames','aud','fs_aud','-v7.3');
                        
                    case 2
                        save([origpath blocknames{i} filesep 'data.mat'],'data','fs_data','chnames','trig','fs_trig','-v7.3');
                        
                    case 3
                        save([origpath blocknames{i} filesep 'data.mat'],'data','fs_data','chnames','aud','fs_aud','trig','fs_trig','-v7.3');
                        
                    otherwise
                        error('Please restart and enter 1, 2, or 3 for trigger vs. audio.')
                end
                
            end
            
            clear record;
            clear hdr;
            
        % Added by Vishal - Forced/hard coded the sampling rates
        
        case 'nwb'
            
            datafile = dir([origpath blocknames{i} filesep '*.nwb']);
            
            error("Hard-coded fs! Please change code!");
            
            if length(datafile) > 1
                error('Multiple .nwb files. Please clean up.');
            end
            
            datafile = datafile.name;
            nwb = nwbRead([origpath blocknames{i} filesep datafile]);
            
            data = nwb.acquisition.get("ieeg").data.load;
            aud = nwb.acquisition.get("audio").data.load;
            
            fs_data = 512; % Hz
            fs_aud = 512; % Hz

        % Added by Vishal to work with the Ripple System at NYU

        case 'ripple'
            warning("Add Ripple Only functions here!");

            % If data.mat is already saved, ask whether to load that instead of original files
            if exist([origpath blocknames{i} filesep 'data.mat'],'file')
                loadfromdata = input('Load from data.mat? ');
            else
                loadfromdata = 0;
            end
            
            if loadfromdata
                disp('Loading from data.mat.');
                load([origpath blocknames{i} filesep 'data.mat']); % load data
                
                % Get fs for each var if they don't exist
                if ~exist('fs_data','var'), fs_data = input('What is fs_data? '); end % data
                if exist('aud','var') && ~exist('fs_aud','var'), fs_aud = input('What is fs_aud? '); end % aud
                if exist('trig','var') && ~exist('fs_trig','var'), fs_trig = input('What is fs_trig? '); end % trig
                
            else % Otherwise make from scratch
                
                % Read the datafile
                datafile = dir([origpath blocknames{i} filesep '*.edf']);
                if length(datafile) > 1
                    error('Multiple .edf files. Please align and save as data.mat.');
                end
                datafile = datafile.name;
                hdr = edfread([origpath blocknames{i} filesep datafile]);
                
                if isfield(hdr,'label')
                    for j = 1:length(hdr.label)
                        disp([num2str(j) hdr.label(j)]);
                    end
                end
                
                % Define data
                datach = input('Which channels are data? ');
                data = edfread_ripple_dataOnly([origpath blocknames{i} filesep datafile], 'targetsignals', datach); % Read from EDF again
                try allfs_data = hdr.samples(datach);
                    allfs_data = unique(allfs_data);
                    if length(allfs_data) == 1
                        fs_data = allfs_data/hdr.duration;
                    else
                        error('Multiple fs for data channels');
                    end
                catch
                    fs_data = input('What is fs_data? ');
                end
                
                % Confirm fs_data here
                fprintf("Data dimensions: ");
                disp(size(data));
                fprintf("Using fs_data: %.1f\n", fs_data);
                fs_data_ok = input('OK with fs_data? ');
                if ~fs_data_ok

                    fs_data = input('Enter preferred fs_data: ');

                end

                chnames = hdr.label(datach);
                
                % Option of seeing channels to determine
                visualizetrig = input('Visualize channels to find trigger / audio? ');
                if visualizetrig
                    vischan = input('Which channels do you want to see? ');
                    toPlotTemp = edfread_ripple_dataOnly([origpath blocknames{i} filesep datafile], 'targetsignals', vischan); % Read from EDF again
                    figure;
                    for cnt = 1:length(vischan)
                        subplot(length(vischan),1,cnt);
                        plot(toPlotTemp(cnt,:));
                        title(num2str(vischan(cnt)));
                    end
                end
                
                % Define aud and/or trig
                trigoraud = input('Enter 1 for audio, 2 for trigger, or 3 for both: ');
                
                % Get audio if applicable
                if trigoraud == 1 || trigoraud == 3
                    audch = input('Which channels are audio? ');
                    aud = edfread_ripple_dataOnly([origpath blocknames{i} filesep datafile], 'targetsignals', audch); % Read from EDF again
                    try allfs_aud = hdr.samples(audch);
                        allfs_aud = unique(allfs_aud);
                        if length(allfs_aud) == 1
                            fs_aud = allfs_aud/hdr.duration;
                        else
                            error('Multiple fs for aud channels');
                        end
                    catch
                        fs_aud = input('What is fs_aud? ');
                    end
                end
                
                % Get trigger if applicable
                if trigoraud == 2 || trigoraud == 3
                    trigch = input('Which channels are trigger? ');
                    trig = edfread_ripple_dataOnly([origpath blocknames{i} filesep datafile], 'targetsignals', trigch); % Read from EDF again
                    try allfs_trig = hdr.samples(trigch);
                        allfs_trig = unique(allfs_trig);
                        if length(allfs_trig) == 1
                            fs_trig = allfs_trig/hdr.duration;
                        else
                            error('Multiple fs for data channels');
                        end
                    catch
                        fs_trig = input('What is fs_trig? ');
                    end
                end
                
                % Save data
                disp('...saving data.mat');
                switch trigoraud
                    case 1
                        save([origpath blocknames{i} filesep 'data.mat'],'data','fs_data','chnames','aud','fs_aud','-v7.3');
                        
                    case 2
                        save([origpath blocknames{i} filesep 'data.mat'],'data','fs_data','chnames','trig','fs_trig','-v7.3');
                        
                    case 3
                        save([origpath blocknames{i} filesep 'data.mat'],'data','fs_data','chnames','aud','fs_aud','trig','fs_trig','-v7.3');
                        
                    otherwise
                        error('Please restart and enter 1, 2, or 3 for trigger vs. audio.')
                end
                
            end
            
            clear record;
            clear hdr;


            
        case 'neuralynx'

            % ------------------------------------------------------------------
            % Neuralynx / Pegasus (ATLAS) one-file-per-channel .ncs recordings
            %
            % Raw layout expected in <datapath>/original/B#/ :
            %   CSC<n>[_<ssss>].ncs   continuously-sampled neural channels
            %   BNC<n>[_<ssss>].ncs   analog BNC inputs (stereo audio, button)
            %   Events[_<ssss>].nev   event file (read in step 5 if needed)
            %   *.ncs of exactly 16384 bytes are header-only stubs, skipped.
            %
            % Three things make this format different from EDF / Blackrock /
            % TDT and are handled explicitly below rather than assumed:
            %
            %  1. Every channel is a separate file, each with its own 16 kB
            %     header, its own sampling frequency and its own A/D scaling
            %     (-ADBitVolts). CSC and BNC are commonly recorded at
            %     DIFFERENT rates, so fs is read per group and verified to be
            %     identical within a group.
            %  2. The record stream can be discontinuous. Neuralynx writes a
            %     timestamp per 512-sample record, and dropped records leave a
            %     hole. Concatenating records would shorten the recording and
            %     slide every later sample earlier in time, which would break
            %     the audio alignment in step 5. Records are therefore PLACED
            %     on a common time base built from the timestamps, with holes
            %     zero-filled and reported.
            %  3. Hundreds of channels x tens of minutes will not fit in
            %     memory as one matrix (360 ch x 32 kHz x 30 min would be
            %     ~150 GB as double), so channels are read, placed, resampled
            %     and written to HTK ONE AT A TIME, and the shared
            %     resample/write block further down is skipped.
            % ------------------------------------------------------------------

            NLX_SAMP_PER_REC = 512;

            blockpath = [origpath blocknames{i}];
            disp('...reading Neuralynx .ncs files');

            % --- which files, which segment
            [dfiles, dseg] = getncsfiles_NAPLab(blockpath, nlxopts.dataprefix, nlxopts.segment);
            if isempty(dfiles)
                error(['ConvertToHTK_NAPLab: no %s*.ncs files with data in %s. ' ...
                       'Check nlxopts.dataprefix and the block folder.'], ...
                       nlxopts.dataprefix, blockpath);
            end
            [afiles, aseg] = getncsfiles_NAPLab(blockpath, nlxopts.audprefix, nlxopts.segment);

            if ~isempty(afiles) && ~strcmp(dseg, aseg)
                error(['ConvertToHTK_NAPLab: %s data is from segment ''%s'' but ' ...
                       '%s analog is from segment ''%s''. These are different ' ...
                       'acquisition runs and must not be combined.'], ...
                       nlxopts.dataprefix, dseg, nlxopts.audprefix, aseg);
            end
            if isempty(dseg), segtxt = '(no suffix)'; else, segtxt = dseg; end
            fprintf('      segment %s: %d %s channel(s), %d %s channel(s)\n', ...
                    segtxt, numel(dfiles), nlxopts.dataprefix, ...
                    numel(afiles), nlxopts.audprefix);

            % --- restrict neural channels to the requested indices
            availchan = [dfiles.chan];
            if exist('channels','var') && ~isempty(channels)
                missing = setdiff(channels, availchan);
                if ~isempty(missing)
                    error(['ConvertToHTK_NAPLab: %s channel(s) %s were requested but ' ...
                           'have no .ncs file with data in segment %s. Fix channelinds ' ...
                           'rather than letting the channel numbering shift.'], ...
                           nlxopts.dataprefix, mat2str(missing), segtxt);
                end
                [~, keep] = ismember(channels, availchan);
                dfiles = dfiles(keep);
            else
                channels = availchan;   % default: every channel that has data
            end

            % --- restrict analog channels if asked
            if ~isempty(afiles) && ~isempty(nlxopts.audchannels)
                availaud = [afiles.chan];
                missing  = setdiff(nlxopts.audchannels, availaud);
                if ~isempty(missing)
                    error('ConvertToHTK_NAPLab: %s channel(s) %s requested but absent.', ...
                          nlxopts.audprefix, mat2str(missing));
                end
                [~, keep] = ismember(nlxopts.audchannels, availaud);
                afiles = afiles(keep);
            end

            % --- Pegasus data-processing error log: dropped records land here
            ndefile = dir([blockpath filesep '*.nde']);
            for q = 1:numel(ndefile)
                if ndefile(q).bytes > 0
                    warning('ConvertToHTK_NAPLab:ndePresent', ...
                        ['%s is %s and non-empty. Pegasus writes dropped-record and ' ...
                         'other acquisition errors there. Read it before trusting ' ...
                         'the timing of this block.'], ndefile(q).name, ...
                         [num2str(round(ndefile(q).bytes/1024)) ' kB']);
                end
            end

            % --- PASS 1: headers and timestamps only, to build the time base
            fprintf('      pass 1/2: reading headers and timestamps\n');
            nlx = struct('group',{},'chan',{},'name',{},'fs',{},'adbitvolts',{}, ...
                         'ts',{},'nvalid',{},'hdr',{});
            allfiles  = [dfiles(:)' afiles(:)'];
            allgroups = [repmat({'data'},1,numel(dfiles)) repmat({'aud'},1,numel(afiles))];

            for j = 1:numel(allfiles)
                [h, tsj, nvj] = readncs_NAPLab(allfiles(j).path, 'timestamps');
                if h.isempty
                    error(['ConvertToHTK_NAPLab: %s has no records. It should have ' ...
                           'been filtered out as a stub.'], allfiles(j).name);
                end
                nlx(j).group      = allgroups{j};
                nlx(j).chan       = allfiles(j).chan;
                nlx(j).name       = allfiles(j).name;
                nlx(j).fs         = h.fs;
                nlx(j).adbitvolts = h.adbitvolts;
                nlx(j).ts         = tsj;
                nlx(j).nvalid     = nvj;
                h.rawheader       = [];   % don't keep 16 kB x nchan in memory
                nlx(j).hdr        = h;
            end

            isdata = strcmp({nlx.group},'data');
            isaud  = strcmp({nlx.group},'aud');

            % --- one sampling frequency per group
            fs_data = unique(round([nlx(isdata).fs] * 1e6) / 1e6);
            if numel(fs_data) > 1
                disp(fs_data);
                error(['ConvertToHTK_NAPLab: %s channels do not share one sampling ' ...
                       'frequency. They cannot go into one HTK set.'], nlxopts.dataprefix);
            end
            if any(isaud)
                fs_aud = unique(round([nlx(isaud).fs] * 1e6) / 1e6);
                if numel(fs_aud) > 1
                    disp(fs_aud);
                    error('ConvertToHTK_NAPLab: %s channels do not share one sampling frequency.', ...
                          nlxopts.audprefix);
                end
            end

            % --- report the acquisition settings that matter scientifically
            h1 = nlx(find(isdata,1)).hdr;
            fprintf('      %s: fs = %.4f Hz, ADBitVolts = %g (-> uV)\n', ...
                    nlxopts.dataprefix, fs_data, nlx(find(isdata,1)).adbitvolts);
            if any(isaud)
                fprintf('      %s: fs = %.4f Hz\n', nlxopts.audprefix, fs_aud);
            end
            reportnlxfilters(h1, nlxopts.dataprefix);
            if any(isaud)
                reportnlxfilters(nlx(find(isaud,1)).hdr, nlxopts.audprefix);
            end
            if isfield(h1,'InputInverted') && islogical(h1.InputInverted) && h1.InputInverted
                warning('ConvertToHTK_NAPLab:inputInverted', ...
                    ['%s header says -InputInverted True: the stored samples are ' ...
                     'inverted with respect to the amplifier input. They are written ' ...
                     'to HTK as stored (same as FieldTrip / Nlx2MatCSC). Envelope ' ...
                     'measures such as high gamma are unaffected; flip the sign ' ...
                     'yourself before any polarity-dependent analysis.'], nlxopts.dataprefix);
            end

            % --- common time base, anchored on the earliest timestamp of the
            %     whole block so neural and analog share one t = 0
            t0 = min(cellfun(@(t) t(1), {nlx.ts}));
            tend_us = 0;
            for j = 1:numel(nlx)
                tend_us = max(tend_us, ...
                    nlx(j).ts(end) + (nlx(j).nvalid(end) / nlx(j).fs) * 1e6);
            end
            dur_s = (tend_us - t0) * 1e-6;
            fprintf('      block duration from timestamps: %.3f s (%.2f min)\n', ...
                    dur_s, dur_s/60);

            nsamp_data = round(dur_s * fs_data);
            if any(isaud), nsamp_aud = round(dur_s * fs_aud); end

            % --- channel names, indexed BY CHANNEL NUMBER so that
            %     allchnames_B#.mat(channels) works downstream
            chnames = cell(1, max(channels));
            for j = 1:numel(dfiles)
                hj = nlx(j).hdr;
                if isfield(hj,'AcqEntName') && ischar(hj.AcqEntName) && ~isempty(hj.AcqEntName)
                    chnames{dfiles(j).chan} = hj.AcqEntName;
                else
                    chnames{dfiles(j).chan} = [nlxopts.dataprefix num2str(dfiles(j).chan)];
                end
            end
            for j = 1:numel(chnames)
                if isempty(chnames{j}), chnames{j} = ['Ch' num2str(j)]; end
            end

            % --- resampling factors, computed once so every channel gets the
            %     identical filter and output length
            if fs_data <= dataf
                dataf_blk = fs_data; up_d = 1; dn_d = 1;
            else
                dataf_blk = dataf;
                [up_d, dn_d] = rat(dataf_blk / fs_data, 1e-8);
            end
            if any(isaud)
                if fs_aud <= audf
                    audf_blk = fs_aud; up_a = 1; dn_a = 1;
                else
                    audf_blk = audf;
                    [up_a, dn_a] = rat(audf_blk / fs_aud, 1e-8);
                end
            end

            % --- PASS 2: one channel at a time -> place -> resample -> HTK
            fprintf('      pass 2/2: writing HTK (%d neural + %d analog channel(s))\n', ...
                    numel(dfiles), numel(afiles));
            if ~isempty(afiles)
                mkdir([destpath, blocknames{i}, filesep, 'analog']);
            end

            gapmask_data = false(1, nsamp_data);
            if any(isaud), gapmask_aud = false(1, nsamp_aud); end

            % Gap tally. Pegasus typically writes a handful of partial records
            % while acquisition settles, so the same small holes appear on every
            % channel. Warning once per channel would mean hundreds of
            % identical warnings, so they are tallied here and reported once
            % for the block. Anything over maxgapfill_s still stops the run
            % immediately, at the channel where it is found.
            gaptally = struct('name',{},'nmissing',{},'ngaps',{},'longest_s',{}, ...
                              'first_s',{},'last_s',{});
            trailtally = struct('name',{},'len_s',{});

            for j = 1:numel(nlx)

                thisisdata = strcmp(nlx(j).group,'data');
                if thisisdata
                    nsamp = nsamp_data; fs = fs_data;
                else
                    nsamp = nsamp_aud;  fs = fs_aud;
                end

                [~, tsj, nvj, xj] = readncs_NAPLab(nlx(j).hdr.filename, 'all', nlxopts.scale);

                % Place each record at the sample index its timestamp implies.
                % NaN marks samples no record covered.
                y   = nan(1, nsamp);
                idx = round((tsj - t0) * 1e-6 * fs) + 1;
                for r = 1:numel(idx)
                    n = nvj(r);
                    a = idx(r);
                    b = a + n - 1;
                    if a < 1 || b > nsamp
                        % clip rather than error: rounding at the very edges
                        aa = max(a,1); bb = min(b,nsamp);
                        if bb >= aa
                            y(aa:bb) = xj(1 + (aa-a) : n - (b-bb), r);
                        end
                    else
                        y(a:b) = xj(1:n, r);
                    end
                end
                clear xj;

                % Samples no record covered. Two cases, treated differently:
                %   - INTERIOR hole: records were dropped mid-recording. This
                %     is the dangerous one - it means the acquisition lost
                %     data, so it is checked against maxgapfill_s and warned
                %     about loudly.
                %   - TRAILING shortfall: this channel's last record simply
                %     stops before the longest channel in the block does
                %     (short final record, or files closed a record apart).
                %     Routine, so it is only noted.
                % Both are zero-filled, because leaving them out would shift
                % every later sample earlier in time and break step 5.
                hole = isnan(y);
                if any(hole)
                    dh  = diff([false hole false]);
                    rs  = find(dh ==  1);          % run starts
                    re  = find(dh == -1) - 1;      % run ends
                    trailing = (re == nsamp);      % run that touches the end
                    interior = ~trailing;

                    if any(interior)
                        ilen = (re(interior) - rs(interior) + 1);
                        if max(ilen)/fs > nlxopts.maxgapfill_s
                            error(['ConvertToHTK_NAPLab: %s has a %.3f s hole INSIDE the ' ...
                                   'record stream, longer than nlxopts.maxgapfill_s ' ...
                                   '(%.3f s). That is a break in the recording, not a few ' ...
                                   'dropped records. Split the block or raise the limit ' ...
                                   'deliberately.'], ...
                                   nlx(j).name, max(ilen)/fs, nlxopts.maxgapfill_s);
                        end
                        k = numel(gaptally) + 1;
                        gaptally(k).name      = nlx(j).name;
                        gaptally(k).nmissing  = sum(ilen);
                        gaptally(k).ngaps     = numel(ilen);
                        gaptally(k).longest_s = max(ilen)/fs;
                        gaptally(k).first_s   = (min(rs(interior))-1)/fs;
                        gaptally(k).last_s    = max(re(interior))/fs;
                    end

                    if any(trailing)
                        tlen = re(trailing) - rs(trailing) + 1;
                        k = numel(trailtally) + 1;
                        trailtally(k).name  = nlx(j).name;
                        trailtally(k).len_s = sum(tlen)/fs;
                    end

                    y(hole) = 0;
                end
                if thisisdata
                    gapmask_data = gapmask_data | hole;
                else
                    gapmask_aud  = gapmask_aud  | hole;
                end
                clear hole;

                % Resample and write
                if thisisdata
                    if up_d == 1 && dn_d == 1
                        yr = y;
                    else
                        yr = resample(y(:), up_d, dn_d)';
                    end
                    clear y;
                    writehtk([destpath, blocknames{i}, filesep, 'htkraw', filesep, ...
                              'Ch', int2str(nlx(j).chan), '.htk'], yr, dataf_blk);
                else
                    if up_a == 1 && dn_a == 1
                        yr = y;
                    else
                        yr = resample(y(:), up_a, dn_a)';
                    end
                    clear y;
                    writehtk([destpath, blocknames{i}, filesep, 'analog', filesep, ...
                              'a', int2str(nlx(j).chan), '.htk'], yr, audf_blk);
                end
                clear yr;

                if mod(j, 25) == 0 || j == numel(nlx)
                    fprintf('        %d/%d channels written\n', j, numel(nlx));
                end
            end

            % --- one gap report for the whole block
            if ~isempty(gaptally)
                nch   = numel(gaptally);
                allfs = [gaptally.first_s];
                alle  = [gaptally.last_s];
                warning('ConvertToHTK_NAPLab:nlxGap', ...
                    ['%d of %d channel(s) have holes in the record stream. Worst ' ...
                     'channel: %s, %d missing sample(s) in %d gap(s), longest %.1f ms. ' ...
                     'All holes fall between %.3f s and %.3f s from the start of the ' ...
                     'block. They are zero-filled so the time axis stays correct, and ' ...
                     'every range is in nlxinfo_%s.mat (gaps_data_s / gaps_aud_s). ' ...
                     'If they sit in the first second they are the normal Pegasus ' ...
                     'start-up transient; if they sit later, records were dropped and ' ...
                     'you should exclude any trial that overlaps them.'], ...
                     nch, numel(nlx), ...
                     gaptally(find([gaptally.nmissing] == max([gaptally.nmissing]), 1)).name, ...
                     max([gaptally.nmissing]), max([gaptally.ngaps]), ...
                     1000*max([gaptally.longest_s]), min(allfs), max(alle), blocknames{i});
            end
            if ~isempty(trailtally)
                fprintf(['      note: %d channel(s) end up to %.1f ms before the longest ' ...
                         'channel of this block; those tails are zero-padded.\n'], ...
                        numel(trailtally), 1000*max([trailtally.len_s]));
            end

            dataf = dataf_blk;
            if any(isaud), audf = audf_blk; end

            % --- provenance: everything needed to redo or audit this block
            nlxinfo = struct();
            nlxinfo.segment        = dseg;
            nlxinfo.dataprefix     = nlxopts.dataprefix;
            nlxinfo.audprefix      = nlxopts.audprefix;
            nlxinfo.scale          = nlxopts.scale;
            nlxinfo.t0_us          = t0;
            nlxinfo.tend_us        = tend_us;
            nlxinfo.duration_s     = dur_s;
            nlxinfo.fs_data_orig   = fs_data;
            nlxinfo.fs_data_htk    = dataf_blk;
            nlxinfo.datachannels   = channels;
            nlxinfo.datafiles      = {dfiles.name};
            nlxinfo.gaps_data_s    = mask2ranges(gapmask_data, fs_data);
            nlxinfo.gaptally       = gaptally;
            nlxinfo.trailtally     = trailtally;
            nlxinfo.header_data    = h1;
            if any(isaud)
                nlxinfo.fs_aud_orig = fs_aud;
                nlxinfo.fs_aud_htk  = audf_blk;
                nlxinfo.audchannels = [afiles.chan];
                nlxinfo.audfiles    = {afiles.name};
                nlxinfo.gaps_aud_s  = mask2ranges(gapmask_aud, fs_aud);
                nlxinfo.header_aud  = nlx(find(isaud,1)).hdr;
            end
            save([destpath, blocknames{i}, filesep, 'nlxinfo_' blocknames{i} '.mat'], 'nlxinfo');
            fprintf('      saved nlxinfo_%s.mat (time base, gaps, headers)\n', blocknames{i});

            % HTK already written channel by channel; skip the shared block
            htkwritten_data = 1;
            htkwritten_aud  = 1;
            clear nlx gapmask_data gapmask_aud gaptally trailtally;

        case 'gtec'
            
            warning('Some portions of gtec processing are hard-coded; please check!');
            
            datafile = dir([origpath blocknames{i} filesep '*.hdf5']);
            datafile = datafile.name;
            rawdata = h5read([origpath blocknames{i} filesep datafile], '/RawData/Samples');
            
            data = rawdata(1:63,:); %% CHANNELS ARE HARDCODED
            data = double(data);
            fs_data = 4800; %% HARDCODED
            
            aud = rawdata(65,:); %% CHANNELS ARE HARDCODED
            aud = double(aud);
            fs_aud = 4800; %% HARDCODED
            
            reference = rawdata(64,:); %% CHANNELS ARE HARDCODED
            reference = double(reference);
            
        case 'blackrock'
            
            % If I already made the data file, load it
            if exist([origpath blocknames{i} filesep 'data.mat'],'file')
                disp('...loading from data.mat');
                load([origpath blocknames{i} filesep 'data.mat']); % load data
                
            else % Otherwise make from scratch
                % Load data
                data = []; aud = [];
                fnames = dir([origpath blocknames{i} filesep '*.ns*']);
                for l = 1:length(fnames)
                    
                    % Read the file
                    disp(['...opening file ' num2str(l) '/' num2str(length(fnames)) ': ' fnames(l).name]);
                    fname = [origpath blocknames{i} filesep fnames(l).name];
                    file = openNSx(fname,'read');
                    
                    % Display channels and ask user which data is aud/data; load accordingly
                    disp(['Comment: ' file.MetaTags.Comment]); disp('Channels: '); disp(cat(2,{file.ElectrodesInfo.ElectrodeID}',{file.ElectrodesInfo.Label}'));
                    audch = input('Which channels are audio? ');
                    datach = input('Which channels are data? ');
                    if ~isempty(audch)
                        fs_aud = file.MetaTags.SamplingFreq;
                        thisaud = [];
                        if iscell(file.Data)
                            for ll = 1:length(file.Data)
                                thisaud = cat(2,thisaud,double(file.Data{ll}(audch,:)));
                            end
                        else
                            thisaud = cat(2,thisaud,double(file.Data(audch,:)));
                        end
                        aud = cat(2,aud,thisaud);
                    end
                    if ~isempty(datach)
                        fs_data = file.MetaTags.SamplingFreq;
                        thisdata = [];
                        if iscell(file.Data)
                            for ll = 1:length(file.Data)
                                thisdata = cat(2,thisdata,double(file.Data{ll}(datach,:)));
                            end
                        else
                            thisdata = cat(2,thisdata,double(file.Data(datach,:)));
                        end
                        data = cat(2,data,thisdata);
                        chnames = {file.ElectrodesInfo(datach).Label};
                    end
                    
                end
                
            end
            
        otherwise
            error(['Datatype "' datatype '" not recognized.']);
            
    end
    
    
    %% Resample and write to HTK

    % Data
    % Resample data unless the orig sampling is less than desired
    if ~htkwritten_data
    if fs_data <= dataf
        dataf = fs_data;
        data_resampled = data;
    else
        disp(['...resampling data to ' num2str(dataf) 'Hz']);
        [upsamp_data,downsamp_data] = rat(dataf/fs_data,1e-8);
        data_resampled = resample(data', upsamp_data, downsamp_data)'; % resample ECoG to dataf using
    end
    clear data;
    
    % Write htk files for each specified data channel
    disp('...writing data to HTK');
    if  ~exist('channels','var') || isempty(channels) % get channels if not populated (applies to blackrock)
        channels = 1:size(data_resampled,1);
    end
    for j = 1:length(channels) % loop to make htk for each channel
        writehtk([destpath, blocknames{i}, filesep, 'htkraw' filesep, 'Ch', int2str(channels(j)), '.htk'], data_resampled(j,:), dataf);
    end
    clear data_resampled;
    end % ~htkwritten_data
    
    % Audio files if present
    if exist('aud','var') && ~htkwritten_aud
        mkdir([destpath, blocknames{i}, filesep, 'analog']);
        
        % Resample audio unless orig sampling rate is lower than desired
        if fs_aud <= audf
            audf = fs_aud;
            aud_resampled = aud;
        else
            disp(['...resampling audio to ' num2str(audf) 'Hz']);
            [upsamp_aud,downsamp_aud] = rat(audf/fs_aud,1e-8);
            aud_resampled = resample(aud', upsamp_aud, downsamp_aud)'; % resample aud to desired freq
        end
        clear aud;
        
        % Write htk files for each audio channel
        disp('...writing audio to HTK');
        for j = 1:size(aud_resampled,1)
            writehtk([destpath, blocknames{i}, filesep, 'analog', filesep, 'a', int2str(j), '.htk'], aud_resampled(j,:), audf); % audio htk
        end
        clear aud_resampled;
        
    end
    
    % Trigger files if present
    if exist('trig','var')
        mkdir([destpath, blocknames{i}, filesep, 'trigger']);
        % Write htk files for each trigger channel
        disp('...writing trigger to HTK');
        for j = 1:size(trig,1)
            writehtk([destpath, blocknames{i}, filesep, 'trigger', filesep, 't', int2str(j), '.htk'], trig(j,:), fs_trig); % trigger htk
        end
    end
    
    % Do reference resample and htk if present
    if exist('reference','var')
        mkdir([destpath, blocknames{i}, filesep, 'reference']);
        disp('...resampling reference');
        reference_resampled = resample(reference', m_data*upsamp_data, downsamp_data)';
        clear reference;
        disp('...writing reference to HTK');
        for j = 1:size(reference_resampled,1)
            writehtk([destpath, blocknames{i}, filesep, 'reference' filesep, 'Ch', int2str(channels(j)), '.htk'], reference_resampled(j,:), dataf);
        end
    end
    
    % Save chnames if present
    if exist('chnames','var') && ~isempty(chnames)
        disp('...saving chnames');
        chnames = strtrim(chnames);
        save([datapath filesep 'original' filesep blocknames{i} filesep 'allchnames_' blocknames{i} '.mat'],'chnames');
    else
        writechnames = input('Write channel names using trode lengths / names? '); % if the chnames weren't loaded before, option to put in the info to the WriteChNames funciton which will concatenate and save to appropriate location
        if writechnames
            trodenames = input('Input trode names as cell array: ');
            trodelens = input('Input trode lengths as array: ');
            WriteChNames_NAPLab(origpath(1:end-10),blocks,trodenames,trodelens);
        end
    end
    
    disp(['Completed ' blocknames{i}]);
    
    
end

fprintf('Completed ConvertToHTK \n');

end



%% ------------------------------------------------------------------------
function reportnlxfilters(hdr, label)
% Print the Neuralynx acquisition filter settings of one channel group.
% These decide which frequency bands actually survive in the file, so they
% must be checked before any band-limited analysis (e.g. high gamma, 70-150
% Hz, needs the high cut well above 150 Hz and the recording rate above
% ~400 Hz).

lo = 'n/a'; hi = 'n/a';
if isfield(hdr,'DspLowCutFrequency'),  lo = num2str(hdr.DspLowCutFrequency);  end
if isfield(hdr,'DspHighCutFrequency'), hi = num2str(hdr.DspHighCutFrequency); end

loen = '';
hien = '';
if isfield(hdr,'DSPLowCutFilterEnabled') && islogical(hdr.DSPLowCutFilterEnabled)
    if hdr.DSPLowCutFilterEnabled, loen = ' (on)'; else, loen = ' (OFF)'; end
end
if isfield(hdr,'DSPHighCutFilterEnabled') && islogical(hdr.DSPHighCutFilterEnabled)
    if hdr.DSPHighCutFilterEnabled, hien = ' (on)'; else, hien = ' (OFF)'; end
end

fprintf('      %s acquisition filters: low cut %s Hz%s, high cut %s Hz%s\n', ...
        label, lo, loen, hi, hien);

if isfield(hdr,'DspHighCutFrequency') && isnumeric(hdr.DspHighCutFrequency) ...
        && hdr.DspHighCutFrequency < 200
    warning('ConvertToHTK_NAPLab:lowAntiAlias', ...
        ['%s was recorded with a high cut at %g Hz. The high gamma band ' ...
         '(70-150 Hz) is attenuated or absent in these files, so step 2 ' ...
         'would return filter noise rather than signal. Use the wideband ' ...
         'channels instead.'], label, hdr.DspHighCutFrequency);
end

end


%% ------------------------------------------------------------------------
function r = mask2ranges(mask, fs)
% Convert a logical missing-sample mask into an [n x 2] list of
% [start_s end_s] intervals relative to the start of the block.

if isempty(mask) || ~any(mask)
    r = zeros(0,2);
    return
end
mask = logical(mask(:))';
d    = diff([false mask false]);
a    = find(d ==  1);
b    = find(d == -1) - 1;
r    = [(a(:)-1)/fs, b(:)/fs];

end
