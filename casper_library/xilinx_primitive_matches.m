function match = xilinx_primitive_matches(blk, primitive, links)
% Match a saved Xilinx reference or its instantiated SysGen primitive.
switch primitive
    case 'AddSub'
        id = 'addsub'; masks = {'Adder/Subtracter Block'};
    case 'Concat'
        id = 'concat'; masks = {'Bus Concatenator Block', 'Concat Block', 'Concatenate Block'};
    case 'Constant'
        id = 'constant'; masks = {'Constant Block Block', 'Constant Block'};
    case 'Convert'
        id = 'convert'; masks = {'Type Converter Block'};
    case 'Counter'
        id = 'counter'; masks = {'Counter Block'};
    case 'Delay'
        id = 'delay'; masks = {'Delay Block'};
    case 'Inverter'
        id = 'inv'; masks = {'Inverter Block', 'Inverter Block Block'};
    case 'Logical'
        id = 'logical'; masks = {'Logical Block Block', 'Logical Block'};
    case 'Mult'
        id = 'mult'; masks = {'Multiplier Block'};
    case 'Mux'
        id = 'mux'; masks = {'Bus Multiplexer Block', 'Mux Block'};
    case 'Negate'
        id = 'negate'; masks = {'Negate Block Block', 'Negate Block'};
    case 'Register'
        id = 'register'; masks = {'Register Block'};
    case 'Reinterpret'
        id = 'reinterpret'; masks = {'Type Reinterpreter Block'};
    case 'Relational'
        id = 'relational'; masks = {'Arithmetic Relational Operator Block'};
    case 'ROM'
        id = 'rom'; masks = {'Single Port Read-Only Memory Block', 'Read Only Memory Block', 'ROM Block'};
    case 'Shift'
        id = 'shift'; masks = {'Binary Shift Operator Block', 'Shift Block', 'Shifter Block'};
    case 'Single Port RAM'
        id = 'spram'; masks = {'Single Port Random Access Memory Block'};
    case 'Slice'
        id = 'slice'; masks = {'Bit Slice Extractor Block'};
    otherwise
        match = false;
        return
end
kind = get_param(blk, 'BlockType');
match = false;
if ~ismember(kind, {'Reference', 'S-Function'}), return, end
params = get_param(blk, 'ObjectParameters');
if nargin < 3
    links = {get_param(blk, 'ReferenceBlock'), get_param(blk, 'AncestorBlock')};
end
if strcmp(kind, 'Reference') || isfield(params, 'SourceBlock')
    try
        links{end+1} = get_param(blk, 'SourceBlock');
    catch ex
        if ~strcmp(ex.identifier, 'Simulink:Commands:ParamUnknown'), rethrow(ex); end
    end
end
links = strtrim(regexprep(links, '\s+', ' '));
links = links(~cellfun(@isempty, links));
pattern = ['^(?:xbsIndex_r4|xbsBasic_r4|xbsMemory_r4|xbsMath_r4|xbsTypes_r4|hdlIndex|hdlBasic|hdlMemory|hdlMath|hdlDataTypes|hdlTypes)/' primitive '$'];
if any(cellfun('isempty', regexpi(links, pattern, 'once'))), return, end
if strcmp(kind, 'Reference')
    match = ~isempty(links);
elseif strcmp(get_param(blk, 'FunctionName'), 'sysgen')
    if isfield(params, 'block_type')
        match = strcmpi(get_param(blk, 'block_type'), id);
    else
        match = any(strcmpi(get_param(blk, 'MaskType'), [masks, strcat('Xilinx ', masks)]));
    end
end
end
