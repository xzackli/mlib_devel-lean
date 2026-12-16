function check_adc_rfdc_masks(scratch)
% Run in a configured Model Composer session with DSP and Fixed-Point Designer.
% All diagrams live in memory. The peripheral export is consumed by the Jasper check.
root = fileparts(fileparts(fileparts(mfilename('fullpath'))));
old_path = path;
restore_path = onCleanup(@() path(old_path));
addpath(fullfile(root, 'casper_library'), fullfile(root, 'xps_library'), fullfile(root, 'jasper_library'));

% Supply only the device discovery result. Exercise the real mask, popups,
% cache, Gateway In blocks and line drawing without requiring a platform IP.
fid = fopen(fullfile(scratch, 'get_rfsoc_properties.m'), 'w');
fprintf(fid, ['function [gen, adc, dac, na, nd, hi, lo] = get_rfsoc_properties(~)\n' ...
    'gen=1; adc=''quad''; dac=''quad''; na=4; nd=4; hi=2058; lo=500;\nend\n']);
fclose(fid);
addpath(scratch);

model = get_param(new_system, 'Name');
cleanup = onCleanup(@() close_system(model, 0));
open_system(model);
add_export_blocks(model);
check_rfdc_redraw(model, scratch);
check_generic_rename(model);
check_interrupted_redraw(model);
end

function add_export_blocks(model)
platform = [model '/platform'];
add_block('built-in/Subsystem', platform, 'Tag', 'xps:xsg');
m = Simulink.Mask.create(platform);
m.addParameter('Type', 'edit', 'Name', 'hw_sys', 'Value', 'fixture', 'Evaluate', 'off');
add_block('built-in/Subsystem', [model '/hub'], 'Tag', 'genX');
for item = {'exact', 'near', 'legacy'}
    name = item{1};
    blk = [model '/' name];
    add_block('built-in/Subsystem', blk, 'Tag', 'xps:vla_dts');
    m = Simulink.Mask.create(blk);
    m.addParameter('Type', 'edit', 'Name', 'port', 'Value', 'a', 'Evaluate', 'off');
    if ~strcmp(name, 'legacy')
        expr = '2';
        if strcmp(name, 'near'), expr = '2 + 2^-20'; end
        m.addParameter('Type', 'edit', 'Name', 'mux_factor_bits', 'Value', expr, 'Evaluate', 'on');
    end
end
end

function check_rfdc_redraw(model, scratch)
blk = copy_for_redraw(model, 'rfdc', 'rf');
m = Simulink.Mask.get(blk);
set_param(blk, 'ADCRTS', 'off');
for tile = 224:231
    set_param(blk, sprintf('t%d_enable_mts', tile), 'off');
    tile_enable = 'off';
    if tile < 228, tile_enable = 'on'; end
    set_param(blk, sprintf('Tile%d_enable', tile), tile_enable);
    if tile < 228
        set_param(blk, sprintf('t%d_sample_rate', tile), '2048');
        for lane = 0:3
            slice = sprintf('t%d_QT_adc%d_', tile, lane);
            m.getParameter([slice 'digital_output']).TypeOptions = {'Real'};
            m.getParameter([slice 'dec_mode']).TypeOptions = {'1x', '2x', '4x', '8x'};
            set_param(blk, [slice 'enable'], 'on', [slice 'digital_output'], 'Real');
            m.getParameter([slice 'mixer_type']).TypeOptions = {'Coarse'};
            m.getParameter([slice 'sample_per_cycle']).TypeOptions = {'2', '4', '8'};
        end
    end
end

% A phase edit alone leaves the drawing key unchanged. Validate on a hit too.
field = 't224_QT_adc0_nco_phase';
m.getParameter('t224_QT_adc0_mixer_type').TypeOptions = {'Fine'};
set_param(blk, 't224_QT_adc0_mixer_type', 'Fine', field, '90');
rfdc_mask(blk, false);
set_param(blk, field, '90.0000009536743164');
try
    rfdc_mask(blk, false);
    error('Test expected a fractional phase diagnostic');
catch err
    assert(strcmp(err.identifier, 'casper:RFDCInvalidNCOPhase') && ...
           contains(err.message, blk) && contains(err.message, field), err.message);
end
set_param(blk, field, '90');
first = [4 2 2 8; 8 2 2 4; 2 2 2 2; 2 2 2 2];
second = [2 4 8 2; 2 8 4 2; 2 2 2 2; 2 2 2 2];
assert(hashcell({first}) == hashcell({second}));
for widths = {first, second, first}
    w = widths{1};
    for row = 1:4
        for col = 1:4
            slice = sprintf('t%d_QT_adc%d_', 223+row, col-1);
            set_param(blk, [slice 'dec_mode'], sprintf('%dx', 8/w(row,col)), ...
                           [slice 'sample_per_cycle'], num2str(w(row,col)));
        end
    end
    rfdc_mask(blk, false);
    data = get_param(blk, 'UserData');
    assert(isequal(data.parameters.ADCWidths, w));
    if isequal(w, second), assert(data.state == first_hash); end
    first_hash = data.state;
    for row = 1:4
        for col = 1:4
            gateway = sprintf('%s/%s_m%d%d_axis_tdata', blk, clear_name(blk), row-1, col-1);
            assert(str2double(get_param(gateway, 'n_bits')) == 16*w(row,col));
        end
    end
end

% An enabled DAC must reject an empty width menu before saving the drawing.
slice = 't228_QT_dac0_';
set_param(blk, 'Tile228_enable', 'on', 't228_sample_rate', '9000');
for lane = 1:3, set_param(blk, sprintf('t228_QT_dac%d_enable', lane), 'off'); end
set_param(blk, [slice 'enable'], 'on', [slice 'analog_output'], 'Real');
m.getParameter([slice 'mixer_mode']).TypeOptions = {'Real -> Real'};
m.getParameter([slice 'inter_mode']).TypeOptions = {'1x', '2x', '4x', '8x'};
set_param(blk, [slice 'mixer_mode'], 'Real -> Real');
width = m.getParameter([slice 'sample_per_cycle']);
for factor = [2 1 2]
    set_param(blk, [slice 'inter_mode'], sprintf('%dx', factor));
    update_axis_clk_label(blk, 228);
    if factor == 1
        assert(isequal(width.TypeOptions(:), {'NaN'}) && strcmp(width.Enabled, 'off'));
        assert(strcmp(get_param(blk, [slice 'sample_per_cycle']), 'NaN'));
        assert(strcmp(get_param(blk, 't228_axi_stream_clk'), '*Axis Clocking Invalid*'));
        try
            rfdc_mask(blk, false);
            error('Test expected an invalid DAC width');
        catch err
            assert(strcmp(err.identifier, 'casper:RFDCInvalidDACWidth'), err.message);
        end
        assert(isequaln(saved, get_param(blk, 'UserData')));
    else
        assert(isequal(str2double(width.TypeOptions(:)), (9:16)') && strcmp(width.Enabled, 'on'));
        selected = str2double(get_param(blk, [slice 'sample_per_cycle']));
        assert(ismember(selected, 9:16));
        assert(str2double(get_param(blk, [slice 'req_axis_clk'])) == round(4500/selected, 3));
        rfdc_mask(blk, false);
        saved = get_param(blk, 'UserData');
        assert(saved.parameters.DACWidths(1,1) == selected);
    end
end

% Disable the tile with its invalid slice still checked, then export with
% the ADC tiles active. The tile-enable checkbox has no clock callback.
set_param(blk, [slice 'inter_mode'], '1x');
update_axis_clk_label(blk, 228);
set_param(blk, 'Tile228_enable', 'off');
for tile = 224:227
    update_axis_clk_label(blk, tile);
end
rfdc_mask(blk, false);
assert(strcmp(get_param(blk, [slice 'enable']), 'on'));
assert(strcmp(get_param(blk, 't228_axi_stream_clk'), '*Axis Clocking Invalid*'));
gen_block_file(scratch, fullfile(scratch, 'peripherals.yml'));
end

function check_generic_rename(model)
adc = copy_for_redraw(model, 'generic_adc', 'adc_Aa');
previous = [];
for name = {'adc_Aa', 'adc_BB', 'adc_Aa'}
    set_param(adc, 'Name', name{1});
    adc = [model '/' name{1}];
    generic_adc_init(adc, 'in', 1, 'out', 2, 'bits', 8);
    data = get_param(adc, 'UserData');
    assert(isempty(previous) || data.state == previous);
    assert(strcmp(data.parameters.gateway_prefix, clear_name(adc)));
    previous = data.state;
    names = get_param(adc, 'Blocks');
    gateways = names(endsWith(names, '_user_data0') | endsWith(names, '_user_data1'));
    assert(numel(gateways) == 2 && all(startsWith(gateways, [clear_name(adc) '_'])));
end
end

function check_interrupted_redraw(model)
adc = copy_for_redraw(model, 'adc_sim', 'sim_adc');
draw = @(bits) adc_sim_init(adc, 'nStreams', 2, 'bit_width', bits);
draw(8);
wires = connections(adc);
p = get_param([adc '/s0'], 'PortHandles');
line = get_param(p.Inport, 'Line');
assert(line ~= -1);
try
    draw(struct());
    error('Test expected an invalid bit width');
catch err
    assert(contains(err.message, 'bit_width'), err.message);
end
assert(get_param(p.Inport, 'Line') == line);
% Remove the destination of an internal line to fail after delete_lines.
set_param([adc '/of'], 'Name', 'missing_of');
try
    draw(10);
    error('Test expected a failure wiring the overflow output');
catch err
    data = get_param(adc, 'UserData');
    assert(isempty(data.state) && get_param(p.Inport, 'Line') == -1, err.message);
end
set_param([adc '/missing_of'], 'Name', 'of');
draw(8);
assert(isequal(connections(adc), wires));
p = get_param([adc '/s0'], 'PortHandles');
line = get_param(p.Inport, 'Line');
assert(strcmp(get_param(get_param(line, 'SrcBlockHandle'), 'Name'), 'sample0_quantize'));
check_generated_quantizer([adc '/sample0_quantize']);
end

function wires = connections(blk)
% Record the driver of every child input, including the downsample branches.
wires = {};
blocks = get_param(blk, 'Blocks');
for i = 1:numel(blocks)
    ports = get_param([blk '/' blocks{i}], 'PortConnectivity');
    for k = 1:numel(ports)
        if ~isempty(ports(k).SrcBlock)
            wires{end+1} = sprintf('%s/%d -> %s/%d', get_param(ports(k).SrcBlock, 'Name'), ...
                ports(k).SrcPort, blocks{i}, k);
        end
    end
end
wires = sort(wires);
end

function blk = copy_for_redraw(model, source, name)
blk = [model '/' name];
add_block(['xps_library/ADCs/' source], blk);
set_param(blk, 'LinkStatus', 'inactive');
% Apply a complete edit at once, then call the production initializer.
set_param(blk, 'MaskInitialization', '', 'MaskCallbacks', repmat({''}, size(get_param(blk, 'MaskCallbacks'))));
end

function check_generated_quantizer(chart)
model = get_param(new_system, 'Name');
cleanup = onCleanup(@() close_system(model, 0));
add_block(chart, [model '/quantize']);
add_block('built-in/Constant', [model '/raw'], 'SampleTime', '1');
add_block('simulink/Sinks/To Workspace', [model '/codes'], ...
    'VariableName', 'codes', 'SaveFormat', 'Array', 'FixptAsFi', 'on');
add_line(model, 'raw/1', 'quantize/1');
add_line(model, 'quantize/1', 'codes/1');
adc_type = numerictype(0, 8, 0);
slope_three = numerictype(0, 12, 3, 0);
aligned_bias = numerictype(0, 12, 3, 3);
wide_fraction = numerictype(0, 12, 3);
% Input, expected ADC code, compiled output type.
cases = {
    fi(6, slope_three),     6,   slope_three
    fi(300, slope_three),   255, slope_three
    fi(7,0,12,3,1),         7,   adc_type
    fi(301,0,12,3,1),       255, adc_type
    fi(-2,1,4,3,1),         0,   adc_type
    fi(300, aligned_bias),  255, aligned_bias
    fi(511,0,2,1,511),      255, adc_type
    fi(-256,1,2,1,-257),    0,   adc_type
    fi(255.25,0,2,0.25,255.25), 255, adc_type
    fi(7.5,0,8,3),          8,   adc_type
    fi(31.875,0,8,3),       32,  adc_type
    fi(0.75,0,8,8),         1,   adc_type
    fi(0.75,0,8,0.75,0),    1,   adc_type
    fi(7.5, wide_fraction), 8,   wide_fraction
};
workspace = get_param(model, 'ModelWorkspace');
set_param([model '/raw'], 'Value', 'lane', 'OutDataTypeStr', 'Inherit: Inherit from ''Constant value''');
for i = 1:size(cases, 1)
    assignin(workspace, 'lane', cases{i,1});
    result = sim(model, 'StopTime', '0', 'ReturnWorkspaceOutputs', 'on');
    code = result.get('codes');
    if isa(code, 'uint8')
        actual_type = adc_type;
    else
        assert(isfi(code), 'Unexpected logged class %s in case %d', class(code), i);
        actual_type = numerictype(code);
    end
    assert(isequal(actual_type, cases{i,3}) && isequal(double(code), cases{i,2}), ...
        'Unexpected quantizer output type or value in case %d', i);
end
end
