function parallel_to_serial_converter_init(blk, varargin)

% The two-width mask and packetizer use the legacy MSB-first wire order.
% Pass 'chunk_order', 'LSB-first' to load the least significant chunk first.
clog('parallel_to_serial_converter_init: pre same_state', 'trace');

defaults = {'chunk_order', 'MSB-first', 'draw_version', 1};
check_mask_type(blk, 'parallel_to_serial_converter');

pin_width = get_var('pin_width', 'defaults', defaults, varargin{:});
sout_width = get_var('sout_width', 'defaults', defaults, varargin{:});
chunk_order = get_var('chunk_order', 'defaults', defaults, varargin{:});

[~, sout_width, num_shifter_units] = serializer_widths(pin_width, sout_width);

if ~ischar(chunk_order) || ~any(strcmp(chunk_order, {'MSB-first', 'LSB-first'}))
    error('Chunk order must be MSB-first or LSB-first');
end

if same_state_exact(blk, 'defaults', defaults, varargin{:}), return, end
clog('parallel_to_serial_converter_init: post same_state', 'trace');
munge_block(blk, varargin{:});

delete_lines(blk);

% Legacy cleanup after invalid widths could leave the drawing without ports.
reuse_block(blk, 'pin', 'built-in/inport', 'Port', '1', 'Position', [25 243 55 257]);
reuse_block(blk, 'ld', 'built-in/inport', 'Port', '2', 'Position', [25 28 55 42]);
reuse_block(blk, 'shift', 'built-in/inport', 'Port', '3', 'Position', [25 198 55 212]);
reuse_block(blk, 'sout', 'built-in/outport', 'Port', '1', ...
    'Position', [220 + num_shifter_units*200, 26, 280 + num_shifter_units*200, 74]);
if ~ismember('filler', get_param(blk, 'Blocks'))
    reuse_block(blk, 'filler', 'xbsIndex_r4/Constant', ...
        'const', '0', 'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
        'bin_pt', '0', 'explicit_period', 'on', 'period', '1', ...
        'Position', [120 32 175 58]);
end
set_param([blk, '/filler'], 'n_bits', sprintf('%.0f', sout_width));

add_line(blk, 'ld/1', 'Logical/1');
add_line(blk, 'shift/1', 'Logical/2');

for k = 1:num_shifter_units,
    % add the block
    new_blk_name = ['shifter_unit',num2str(k)];
    if strcmp(chunk_order, 'LSB-first')
        pin_offset = (num_shifter_units-k)*sout_width;
    else
        pin_offset = (k-1)*sout_width;
    end
    reuse_block(blk, new_blk_name, 'casper_library_flow_control/shifter_unit', ...
        'data_width', sprintf('%.0f', sout_width), 'pin_offset', sprintf('%.0f', pin_offset), ...
        'Position', [220 + (k-1)*200, 26, 280 + (k-1)*200, 74]);
    add_line(blk, 'ld/1', [new_blk_name, '/1']); % add the select line
    
    % connect the 'prev' input
    if (k == 1)
        add_line(blk, 'filler/1', [new_blk_name, '/2']);
    else
        add_line(blk, ['shifter_unit',num2str(k-1),'/1'], [new_blk_name, '/2']);
    end
    
    % connect the 'pin' input
    add_line(blk, 'pin/1', [new_blk_name,'/3']);
    
    % connect the 'reg_en' input
    add_line(blk, 'Logical/1', [new_blk_name,'/4']);
end
add_line(blk, [new_blk_name, '/1'], 'sout/1');

clean_blocks(blk);
set_param(blk, 'AttributesFormatString', chunk_order);
save_state(blk, 'defaults', defaults, varargin{:});
clog('parallel_to_serial_converter_init: exiting', 'trace');
