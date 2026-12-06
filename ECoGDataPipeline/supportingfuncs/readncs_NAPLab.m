function [hdr, ts, nvalid, x] = readncs_NAPLab(filename, mode, scale)
% readncs_NAPLab  Read a Neuralynx continuously-sampled (.ncs) file.
%
%   hdr                       = readncs_NAPLab(fname, 'header')
%   [hdr, ts, nvalid]         = readncs_NAPLab(fname, 'timestamps')
%   [hdr, ts, nvalid, x]      = readncs_NAPLab(fname, 'all', scale)
%
% Inputs:
%   filename : full path to a .ncs file
%   mode     : 'header'     - parse the 16 kB ASCII header only (no record I/O)
%              'timestamps' - header + one timestamp / nvalid per record.
%                             Cheap (8+4 bytes per 1044-byte record); use this
%                             to work out the common time base across channels
%                             before reading any samples.
%              'all'        - header + timestamps + the sample matrix
%                             (default)
%   scale    : units for x, only used when mode is 'all'
%              'uv'    - microvolts  = ADC * ADBitVolts * 1e6   (default)
%              'volts' - volts       = ADC * ADBitVolts
%              'adc'   - raw signed 16-bit A/D values, unscaled
%
% Outputs:
%   hdr    : struct of header fields. Names are the Neuralynx keys with the
%            leading '-' removed (hdr.SamplingFrequency, hdr.ADBitVolts,
%            hdr.InputInverted, ...). Numeric-looking values are converted to
%            double, 'True'/'False' to logical; everything else stays char.
%            Always set, in addition to the file's own keys:
%              hdr.filename, hdr.nrecords, hdr.fs, hdr.adbitvolts,
%              hdr.channelnumber, hdr.recordsize, hdr.isempty
%   ts     : [nrecords x 1] Neuralynx timestamp (microseconds) of the FIRST
%            sample of each record, as double (exact: < 2^53 us ~ 285 years)
%   nvalid : [nrecords x 1] number of valid samples in each record (<= 512;
%            normally 512 except possibly in the last record)
%   x      : [512 x nrecords] samples, column j holding record j. Samples
%            beyond nvalid(j) are set to NaN so an incomplete final record
%            cannot be mistaken for data. NO gap filling is done here - the
%            records are returned exactly as stored, and it is the caller's
%            job to place them on a time base using ts (see
%            ConvertToHTK_NAPLab, case 'neuralynx').
%
% Format (Neuralynx .ncs, RecordSize 1044, verified against the header field
% '-RecordSize' written by Pegasus / Cheetah):
%   bytes 0 .. 16383        : ASCII header, 16*1024 bytes
%   then nrecords records of 1044 bytes each, little-endian:
%       int64/uint64  qwTimeStamp        (8 bytes)  us, start of record
%       uint32        dwChannelNumber    (4 bytes)
%       uint32        dwSampleFreq       (4 bytes)  Hz
%       uint32        dwNumValidSamples  (4 bytes)  <= 512
%       int16         snSamples[512]     (1024 bytes)
%   A file of exactly 16384 bytes is a header-only stub (acquisition opened
%   the file but no record was written); hdr.isempty is true and ts/x are
%   returned empty. Pegasus creates these routinely, so callers must skip
%   them rather than treat them as a zero-length channel.
%
% Scaling: Neuralynx stores A/D units; '-ADBitVolts' converts them to VOLTS
% (not microvolts). The default 'uv' therefore multiplies by ADBitVolts*1e6.
%
% Polarity: if the header says '-InputInverted True' the stored samples are
% inverted with respect to the amplifier input. This function does NOT flip
% them (matching FieldTrip, python-neo and Neuralynx's own Nlx2MatCSC, so
% values stay comparable with other tools) but reports it in
% hdr.InputInverted so the caller can warn.
%
% Written: 12/2025 for the Attention Switch pipeline (Neuralynx / Pegasus ATLAS)

NLX_HEADER_BYTES   = 16 * 1024;
NLX_SAMP_PER_REC   = 512;
NLX_RECORD_BYTES   = 1044;   % 8 + 4 + 4 + 4 + 2*512
NLX_PREAMBLE_BYTES = 20;     % qwTimeStamp + dwChannelNumber + dwSampleFreq + dwNumValidSamples

if ~exist('mode','var')  || isempty(mode),  mode  = 'all'; end
if ~exist('scale','var') || isempty(scale), scale = 'uv';  end

if ~exist(filename,'file')
    error('readncs_NAPLab: file not found: %s', filename);
end

d = dir(filename);
nbytes = d.bytes;

%% Header

fid = fopen(filename, 'r', 'l');   % Neuralynx is little-endian
if fid == -1
    error('readncs_NAPLab: cannot open %s', filename);
end

% Read the header as BYTES, not as char. Pegasus writes at least one Latin-1
% byte in it - the micro sign of '-DspFilterDelay_<micro>s' (0xB5) - which is
% not valid UTF-8. Handing the raw block to regexp as a char string makes it
% fail with "the input string is invalid UTF-8". So: truncate at the first NUL
% (everything after it is zero padding) and keep only printable ASCII, tab, CR
% and LF. The dropped byte only ever appears inside a field NAME, which is
% sanitised into a legal struct field name below anyway.
hdrbytes = fread(fid, NLX_HEADER_BYTES, '*uint8')';
z = find(hdrbytes == 0, 1, 'first');
if ~isempty(z)
    hdrbytes = hdrbytes(1:z-1);
end
okbyte = (hdrbytes >= 32 & hdrbytes <= 126) | hdrbytes == 9 | ...
          hdrbytes == 10 | hdrbytes == 13;
rawhdr = char(hdrbytes(okbyte));

hdr = parsenlxheader(rawhdr);
hdr.filename   = filename;
hdr.rawheader  = rawhdr;
hdr.filebytes  = nbytes;

% Record size: trust the header if it says so, else the format default
if isfield(hdr,'RecordSize') && isnumeric(hdr.RecordSize) && ~isempty(hdr.RecordSize)
    hdr.recordsize = hdr.RecordSize;
else
    hdr.recordsize = NLX_RECORD_BYTES;
end
if hdr.recordsize ~= NLX_RECORD_BYTES
    fclose(fid);
    error(['readncs_NAPLab: %s declares RecordSize %d, but this reader only ' ...
           'handles the 1044-byte / 512-sample .ncs record. Do not guess - ' ...
           'check the file type.'], filename, hdr.recordsize);
end

databytes = nbytes - NLX_HEADER_BYTES;
if databytes < 0
    fclose(fid);
    error('readncs_NAPLab: %s is shorter than the 16 kB header.', filename);
end

hdr.nrecords = floor(databytes / NLX_RECORD_BYTES);
hdr.isempty  = (hdr.nrecords == 0);

if mod(databytes, NLX_RECORD_BYTES) ~= 0
    warning('readncs_NAPLab:partialRecord', ...
        ['%s: %d trailing byte(s) after %d whole records - the file looks ' ...
         'truncated (acquisition interrupted). The partial record is ignored.'], ...
        d.name, mod(databytes, NLX_RECORD_BYTES), hdr.nrecords);
end

% Sampling frequency and A/D scaling, promoted to predictable field names
if isfield(hdr,'SamplingFrequency') && isnumeric(hdr.SamplingFrequency)
    hdr.fs = hdr.SamplingFrequency;
else
    hdr.fs = [];
end
if isfield(hdr,'ADBitVolts') && isnumeric(hdr.ADBitVolts)
    hdr.adbitvolts = hdr.ADBitVolts;
else
    hdr.adbitvolts = [];
end
hdr.channelnumber = [];

ts = []; nvalid = []; x = [];

if strcmpi(mode,'header') || hdr.isempty
    fclose(fid);
    if hdr.isempty && ~strcmpi(mode,'header')
        % header-only stub: nothing to read, caller must skip it
        return
    end
    return
end

%% Timestamps and valid-sample counts (one strided pass each)

% qwTimeStamp at offset 0 of each record
fseek(fid, NLX_HEADER_BYTES, 'bof');
ts = fread(fid, hdr.nrecords, 'uint64', NLX_RECORD_BYTES - 8);

% dwNumValidSamples at offset 16 of each record
fseek(fid, NLX_HEADER_BYTES + 16, 'bof');
nvalid = fread(fid, hdr.nrecords, 'uint32', NLX_RECORD_BYTES - 4);

% dwChannelNumber / dwSampleFreq from the first record, as a cross-check on
% the header (a mismatch means the file is not what the header claims)
fseek(fid, NLX_HEADER_BYTES + 8, 'bof');
chanfs = fread(fid, 2, 'uint32');
if numel(chanfs) == 2
    hdr.channelnumber = chanfs(1);
    recfs             = chanfs(2);
    if ~isempty(hdr.fs) && recfs > 0 && abs(recfs - hdr.fs) > 1e-6
        warning('readncs_NAPLab:fsMismatch', ...
            ['%s: header -SamplingFrequency is %.6f Hz but the records carry ' ...
             'dwSampleFreq %.6f Hz. Using the record value, which is what the ' ...
             'hardware wrote.'], d.name, hdr.fs, recfs);
        hdr.fs = recfs;
    elseif isempty(hdr.fs) && recfs > 0
        hdr.fs = recfs;
    end
end

if isempty(hdr.fs) || hdr.fs <= 0
    fclose(fid);
    error(['readncs_NAPLab: %s has no usable sampling frequency in either the ' ...
           'header or the records.'], d.name);
end

if strcmpi(mode,'timestamps')
    fclose(fid);
    return
end

%% Samples

% snSamples at offset 20 of each record; read 512 int16 then skip the next
% record's 20-byte preamble.
fseek(fid, NLX_HEADER_BYTES + NLX_PREAMBLE_BYTES, 'bof');
x = fread(fid, [NLX_SAMP_PER_REC hdr.nrecords], ...
          [num2str(NLX_SAMP_PER_REC) '*int16=>double'], NLX_PREAMBLE_BYTES);
fclose(fid);

if size(x,2) ~= hdr.nrecords
    warning('readncs_NAPLab:shortRead', ...
        '%s: read %d of %d records.', d.name, size(x,2), hdr.nrecords);
    hdr.nrecords = size(x,2);
    ts     = ts(1:hdr.nrecords);
    nvalid = nvalid(1:hdr.nrecords);
end

% Blank out samples past dwNumValidSamples so a short record cannot be read
% as data. Only ever expected in the last record.
shortrec = find(nvalid < NLX_SAMP_PER_REC);
for k = 1:numel(shortrec)
    j = shortrec(k);
    x(nvalid(j)+1:end, j) = NaN;
end

% Scale
switch lower(scale)
    case 'adc'
        % leave as raw A/D units
    case 'volts'
        if isempty(hdr.adbitvolts)
            error(['readncs_NAPLab: %s has no -ADBitVolts, cannot convert to ' ...
                   'volts. Read with scale ''adc'' if A/D units are intended.'], d.name);
        end
        x = x * hdr.adbitvolts;
    case 'uv'
        if isempty(hdr.adbitvolts)
            error(['readncs_NAPLab: %s has no -ADBitVolts, cannot convert to ' ...
                   'microvolts. Read with scale ''adc'' if A/D units are intended.'], d.name);
        end
        x = x * (hdr.adbitvolts * 1e6);
    otherwise
        error('readncs_NAPLab: unknown scale ''%s'' (use ''uv'', ''volts'' or ''adc'').', scale);
end

end


%% ------------------------------------------------------------------------
function hdr = parsenlxheader(rawhdr)
% Parse the 16 kB Neuralynx ASCII header into a struct.
% Lines look like:   -SamplingFrequency 32000
%                    -ReferenceChannel "Source 10 Subject Ground"
%                    -InputInverted True
% Lines starting with '#' are free text and are kept in hdr.comments.

hdr = struct();
hdr.comments = {};

rawhdr = rawhdr(rawhdr ~= char(0));          % strip the zero padding
lines  = regexp(rawhdr, '[\r\n]+', 'split');

for i = 1:numel(lines)
    L = strtrim(lines{i});
    if isempty(L), continue; end

    if L(1) == '#'
        hdr.comments{end+1} = strtrim(L(2:end));
        continue
    end
    if L(1) ~= '-', continue; end

    rest = L(2:end);
    sp   = find(isspace(rest), 1, 'first');
    if isempty(sp)
        key = rest;
        val = '';
    else
        key = rest(1:sp-1);
        val = strtrim(rest(sp+1:end));
    end

    % Make the key a legal struct field name
    key = regexprep(key, '[^A-Za-z0-9_]', '_');
    if isempty(key) || ~isletter(key(1))
        key = ['f_' key];
    end

    val = strtrim(strrep(val, '"', ''));

    % Convert where it is unambiguous
    if strcmpi(val,'True')
        out = true;
    elseif strcmpi(val,'False')
        out = false;
    else
        num = str2double(val);
        if ~isnan(num) && ~isempty(val)
            out = num;
        else
            out = val;
        end
    end

    % Repeated keys (Pegasus writes some more than once): keep them all
    if isfield(hdr, key)
        if iscell(hdr.(key))
            hdr.(key){end+1} = out;
        else
            hdr.(key) = {hdr.(key), out};
        end
    else
        hdr.(key) = out;
    end
end

end
