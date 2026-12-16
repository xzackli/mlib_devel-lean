function ok = xilinx_constant_identity_ok(block)
% Saved Xilinx references resolve to sysgen S-functions in VMC.
refs = {'xbsIndex_r4/Constant', 'xbsBasic_r4/Constant', 'hdlIndex/Constant', 'hdlBasic/Constant'};
kind = get_param(block, 'BlockType');
if strcmp(kind, 'Reference')
    links = {get_param(block, 'SourceBlock')};
elseif strcmp(kind, 'S-Function') && strcmp(get_param(block, 'FunctionName'), 'sysgen')
    links = {get_param(block, 'ReferenceBlock'), get_param(block, 'AncestorBlock')};
else
    ok = false;
    return;
end
links = strtrim(regexprep(links, '\s+', ' '));
ok = any(cellfun(@(link) any(strcmpi(link, refs)), links));
end
