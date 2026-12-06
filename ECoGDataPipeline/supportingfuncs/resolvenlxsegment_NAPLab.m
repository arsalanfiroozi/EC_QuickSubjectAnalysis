function segment = resolvenlxsegment_NAPLab(nlxopts)
% resolvenlxsegment_NAPLab  Work out which Neuralynx file set to read.
%
%   segment = resolvenlxsegment_NAPLab(nlxopts)
%
% Turns the plain-language pair
%       nlxopts.hassuffix   false / true / []
%       nlxopts.suffix      24, '0024', or []
% into the single value getncsfiles_NAPLab expects:
%       'none'   the un-suffixed files, CSC1.ncs
%       '0024'   the numbered set,      CSC1_0024.ncs
%       []       not stated - let getncsfiles_NAPLab work it out, which
%                errors if more than one set holds data
%
% hassuffix wins when it is set. When it is empty, nlxopts.segment is used
% as given, so the lower-level form still works.
%
% This lives in its own function so that ConvertToHTK_NAPLab and the header
% inspection step in the XCode scripts cannot drift apart on which file set
% they look at - reading the headers of one set and converting another would
% be a confusing way to lose an afternoon.
%
% Written: 12/2025 for the Attention Switch pipeline (Neuralynx / Pegasus ATLAS)

if ~exist('nlxopts','var') || isempty(nlxopts) || ~isstruct(nlxopts)
    segment = [];
    return
end

if ~isfield(nlxopts,'hassuffix') || isempty(nlxopts.hassuffix)
    % Not stated: fall back to the lower-level field
    if isfield(nlxopts,'segment')
        segment = nlxopts.segment;
    else
        segment = [];
    end
    return
end

hassuffix = nlxopts.hassuffix;
if ~(islogical(hassuffix) || isnumeric(hassuffix)) || ~isscalar(hassuffix)
    error('resolvenlxsegment_NAPLab: nlxopts.hassuffix must be true, false or [].');
end

if isfield(nlxopts,'suffix')
    sfx = nlxopts.suffix;
else
    sfx = [];
end

if hassuffix
    if isempty(sfx)
        error(['resolvenlxsegment_NAPLab: nlxopts.hassuffix is true but ' ...
               'nlxopts.suffix is empty. Set nlxopts.suffix to the index the ' ...
               'data files carry, e.g. 24 (or ''0024'') for CSC1_0024.ncs.']);
    end
    segment = sfx;
else
    if ~isempty(sfx)
        warning('resolvenlxsegment_NAPLab:suffixIgnored', ...
            ['nlxopts.hassuffix is false, so nlxopts.suffix (%s) is ignored and ' ...
             'the un-suffixed files are used.'], num2str(sfx));
    end
    segment = 'none';
end

end
