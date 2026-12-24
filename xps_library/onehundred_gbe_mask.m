%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Center for Astronomy Signal Processing and Electronics Research           %
%   http://seti.ssl.berkeley.edu/casper/                                      %
%   Copyright (C) 2006 University of California, Berkeley                     %
%                                                                             %
%   This program is free software; you can redistribute it and/or modify      %
%   it under the terms of the GNU General Public License as published by      %
%   the Free Software Foundation; either version 2 of the License, or         %
%   (at your option) any later version.                                       %
%                                                                             %
%   This program is distributed in the hope that it will be useful,           %
%   but WITHOUT ANY WARRANTY; without even the implied warranty of            %
%   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the             %
%   GNU General Public License for more details.                              %
%                                                                             %
%   You should have received a copy of the GNU General Public License along   %
%   with this program; if not, write to the Free Software Foundation, Inc.,   %
%   51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.               %
%                                                                             %
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

function onehundred_gbe_mask(blk)

    function add_line_s(sys, srcprt, dstprt)
        try
            add_line(sys, srcprt, dstprt);
        catch
            % pass
        end
    end

    function delete_block_s(blockname)
        try
            delete_block(blockname);
        catch
            % pass
        end
    end

    function delete_block_lines_s(blockname)
        try
            delete_block_lines(blockname);
        catch
            % pass
        end
    end

cursys = blk;
set_param(cursys, 'LinkStatus', 'inactive');

% rename gateways
gwi_name = '^(Xilinx )?Gateway In Block$';
gwo_name = '^(Xilinx )?Gateway Out Block$';
gateway_ins = find_system(cursys, 'searchdepth', 1, 'FollowLinks', ...
    'on', 'lookundermasks', 'all', 'RegExp', 'on', 'masktype', gwi_name);
for ctr = 1 : length(gateway_ins)
    gw = gateway_ins{ctr};
    if regexp(get_param(gw, 'Name'), '_tx_afull$')
        set_param(gw, 'Name', clear_name([cursys, '_tx_afull']));
    elseif regexp(get_param(gw, 'Name'), '_tx_overflow$')
        set_param(gw, 'Name', clear_name([cursys, '_tx_overflow']));
    elseif regexp(get_param(gw, 'Name'), '_rx_valid$')
        set_param(gw, 'Name', clear_name([cursys, '_rx_valid']));
    elseif regexp(get_param(gw, 'Name'), '_rx_data$')
        set_param(gw, 'Name', clear_name([cursys, '_rx_data']));
    elseif regexp(get_param(gw, 'Name'), '_rx_source_ip$')
        set_param(gw, 'Name', clear_name([cursys, '_rx_source_ip']));
    elseif regexp(get_param(gw, 'Name'), '_rx_source_port$')
        set_param(gw, 'Name', clear_name([cursys, '_rx_source_port']));
    elseif regexp(get_param(gw, 'Name'), '_rx_dest_ip$')
        set_param(gw, 'Name', clear_name([cursys, '_rx_dest_ip']));
    elseif regexp(get_param(gw, 'Name'), '_rx_dest_port$')
        set_param(gw, 'Name', clear_name([cursys, '_rx_dest_port']));
    elseif regexp(get_param(gw, 'Name'), '_rx_end_of_frame$')
        set_param(gw, 'Name', clear_name([cursys, '_rx_end_of_frame']));
    elseif regexp(get_param(gw, 'Name'), '_rx_bad_frame$')
        set_param(gw, 'Name', clear_name([cursys, '_rx_bad_frame']));
    elseif regexp(get_param(gw, 'Name'), '_rx_overrun$')
        set_param(gw, 'Name', clear_name([cursys, '_rx_overrun']));
    elseif regexp(get_param(gw, 'Name'), '_led_up$')
        set_param(gw, 'Name', clear_name([cursys, '_led_up']));
    elseif regexp(get_param(gw, 'Name'), '_led_rx$')
        set_param(gw, 'Name', clear_name([cursys, '_led_rx']));
    elseif regexp(get_param(gw, 'Name'), '_led_tx$')
        set_param(gw, 'Name', clear_name([cursys, '_led_tx']));
    elseif regexp(get_param(gw, 'Name'), '_rx_size$')
        set_param(gw, 'Name', clear_name([cursys, '_rx_size']));
    else
        errordlg(['Unknown gateway: ', get_param(gw, 'Parent'), '/', ...
            get_param(gw, 'Name')]);
    end
end
gateway_outs = find_system(cursys, 'searchdepth', 1, ...
    'FollowLinks', 'on', 'lookundermasks', 'all', ...
    'RegExp', 'on', 'masktype', gwo_name);
for ctr = 1 : length(gateway_outs)
    gw = gateway_outs{ctr};
    if regexp(get_param(gw, 'Name'), '_rst$')
        set_param(gw, 'Name', clear_name([cursys, '_rst']));
    elseif regexp(get_param(gw, 'Name'), '_tx_valid$')
        set_param(gw, 'Name', clear_name([cursys, '_tx_valid']));
    elseif regexp(get_param(gw, 'Name'), '_tx_end_of_frame$')
        set_param(gw, 'Name', clear_name([cursys, '_tx_end_of_frame']));
    elseif regexp(get_param(gw, 'Name'), '_tx_discard$')
        set_param(gw, 'Name', clear_name([cursys, '_tx_discard']));
    elseif regexp(get_param(gw, 'Name'), '_tx_data$')
        set_param(gw, 'Name', clear_name([cursys, '_tx_data']));
    elseif regexp(get_param(gw, 'Name'), '_tx_dest_ip$')
        set_param(gw, 'Name', clear_name([cursys, '_tx_dest_ip']));
    elseif regexp(get_param(gw, 'Name'), '_tx_dest_port$')
        set_param(gw, 'Name', clear_name([cursys, '_tx_dest_port']));
    elseif regexp(get_param(gw, 'Name'), '_tx_byte_enable$')
        set_param(gw, 'Name', clear_name([cursys, '_tx_byte_enable']));
    elseif regexp(get_param(gw, 'Name'), '_rx_ack$')
        set_param(gw, 'Name', clear_name([cursys, '_rx_ack']));
    elseif regexp(get_param(gw, 'Name'), '_rx_overrun_ack$')
        set_param(gw, 'Name', clear_name([cursys, '_rx_overrun_ack']));
    else
        errordlg(['Unknown gateway: ', get_param(gw, 'Parent'), '/', ...
            get_param(gw, 'Name')]);
    end
end

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
% do debug counters and supporting logic
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

% make sure the terminator and port are there
reuse_block(cursys, 'debug_rst', 'built-in/inport', 'Port', '9', ...
    'Position', [120   130   150   146]);
reuse_block(cursys, 'term1', 'built-in/Terminator', ...
    'Position', [200   135   220   155]);
add_line_s(cursys, 'debug_rst/1', 'term1/1');

try
    debug_ctr_width = get_param(cursys, 'debug_ctr_width');
catch
    debug_ctr_width = '16';
end

% Select the same pipeline stage as the existing RX debug taps.
try
    test_name = [cursys, '/pipeline_led_up'];
    get_param(test_name, 'Mask');
    pipe_no_pipe = 'pipeline';
catch
    pipe_no_pipe = cursys;
end
valid_source = 'rx_debug_valid';
if counter_enabled(cursys, 'rxctr') || counter_enabled(cursys, 'rxerrctr') || ...
        counter_enabled(cursys, 'rxvldctr') || ~strcmp(get_param(cursys, 'rxsnaplen'), '0 - no snap')
    valid_tap = clear_name([pipe_no_pipe, '_rx_valid']);
    if getSimulinkBlockHandle([cursys, '/', valid_tap]) == -1
        error('Missing 100 GbE RX-valid source "%s" in "%s".', valid_tap, cursys);
    end
    reuse_block(cursys, 'rx_debug_zero', 'xbsIndex_r4/Constant', ...
        'arith_type', 'Unsigned', 'const', '0', 'n_bits', '1', 'bin_pt', '0', ...
        'Position', [1180 460 1220 480]);
    reuse_block(cursys, valid_source, 'xbsIndex_r4/Relational', ...
        'mode', 'a!=b', 'op_type', 'Bool', 'latency', '0', ...
        'Position', [1250 410 1300 465]);
    % A nonzero comparison handles both scalar and multi-bit gateway valid.
    delete_block_lines([cursys, '/', valid_source]);
    add_line(cursys, [valid_tap, '/1'], [valid_source, '/1']);
    add_line(cursys, 'rx_debug_zero/1', [valid_source, '/2']);
else
    delete_block_lines_s([cursys, '/', valid_source]);
    delete_block_s([cursys, '/', valid_source]);
    delete_block_s([cursys, '/rx_debug_zero']);
end

function enabled = counter_enabled(sys, name)
    enabled = strcmp(get_param(sys, name), 'on');
    try
        enabled = (enabled || strcmp(get_param(sys, 'debug_en_all'), 'on')) && ...
            ~strcmp(get_param(sys, 'debug_dis_all'), 'on');
    catch
        % Older masks only expose the individual counter checkboxes.
    end
end

function draw_counter(sys, xpos, ypos, targetname, sourcename)
    ctr_name = [targetname, '_ctr'];
    delay_name = [targetname, '_del'];
    delete_block_lines_s([sys, '/', targetname]);
    delete_block_lines_s([sys, '/', ctr_name]);
    delete_block_lines_s([sys, '/', delay_name]);
    if counter_enabled(sys, targetname)
        reuse_block(sys, delay_name, 'xbsIndex_r4/Delay', ...
            'reg_retiming', 'on', 'latency', '1', ...
            'Position', [xpos ypos xpos+20 ypos+25]);
        reuse_block(sys, targetname, 'xps_library/Memory/software_register', ...
            'io_dir', 'To Processor', 'arith_types', '0', ...
            'io_delay', '1', 'bitwidths', debug_ctr_width, ...
            'sim_port', 'off', 'Position', [xpos+150 ypos xpos+200 ypos+20]);
        reuse_block(sys, ctr_name, 'xbsIndex_r4/Counter', ...
            'arith_type', 'Unsigned', 'n_bits', debug_ctr_width, ...
            'explicit_period', 'Explicit', 'period', '1', ...
            'use_behavioral_HDL', 'on', 'rst', 'on', 'en', 'on', ...
            'Position', [xpos+50 ypos xpos+100 ypos+45]);
        add_line_s(sys, 'debug_rst/1', [delay_name, '/1']);
        add_line_s(sys, [delay_name, '/1'], [ctr_name, '/1']);
        if strcmp(sourcename, valid_source)
            add_line(sys, [sourcename, '/1'], [ctr_name, '/2']);
        else
            add_line_s(sys, [sourcename, '/1'], [ctr_name, '/2']);
        end
        add_line_s(sys, [ctr_name, '/1'], [targetname, '/1']);
    else
        delete_block_s([sys, '/', delay_name]);
        delete_block_s([sys, '/', targetname]);
        delete_block_s([sys, '/', ctr_name]);
    end
end

function draw_errorcounter(sys, xpos, ypos, targetname, frame_len, sourceeof, sourcevalid)
    ctr_name = [targetname, '_ctr'];
    nobad_name = [targetname, '_nobad'];
    errchk_name = [targetname, '_errchk'];
    delay_name = [targetname, '_del'];
    delete_block_lines_s([sys, '/', errchk_name]);
    if getSimulinkBlockHandle([sys, '/', errchk_name]) ~= -1 && ...
            strcmp(get_param([sys, '/', errchk_name], 'AncestorBlock'), 'casper_library_communications/frame_len_checker') && ...
            getSimulinkBlockHandle([sys, '/', errchk_name, '/oversize']) == -1
        delete_block_s([sys, '/', errchk_name]);
    end
    delete_block_lines_s([sys, '/', nobad_name]);
    delete_block_lines_s([sys, '/', targetname]);
    delete_block_lines_s([sys, '/', ctr_name]);
    delete_block_lines_s([sys, '/', delay_name]);
    if counter_enabled(sys, targetname)
        reuse_block(sys, delay_name, 'xbsIndex_r4/Delay', ...
            'reg_retiming', 'on', 'latency', '1', ...
            'Position', [xpos ypos xpos+20 ypos+25]);
        reuse_block(sys, targetname, 'xps_library/Memory/software_register', ...
            'io_dir', 'To Processor', 'arith_types', '0', ...
            'io_delay', '1', 'bitwidths', debug_ctr_width, ...
            'sim_port', 'off', 'Position', [xpos+150 ypos xpos+200 ypos+20]);
        reuse_block(sys, errchk_name, 'casper_library_communications/frame_len_checker', ...
            'frame_len', frame_len, ...
            'Position', [xpos-100, ypos, xpos, ypos+45]);
        set_param([sys, '/', errchk_name], 'LinkStatus', 'inactive');
        reuse_block(sys, nobad_name, 'xbsIndex_r4/Constant', ...
            'arith_type', 'Boolean', 'const', '0', 'explicit_period', 'on', 'period', '1', ...
            'Position', [xpos-150 ypos+30 xpos-130 ypos+45]);
        reuse_block(sys, ctr_name, 'xbsIndex_r4/Counter', ...
            'arith_type', 'Unsigned', 'n_bits', debug_ctr_width, 'explicit_period', 'Explicit', ...
            'period', '1', 'use_behavioral_HDL', 'on', 'rst', 'on', 'en', 'on', ...
            'Position', [xpos+50 ypos xpos+100 ypos+45]);
        add_line(sys, [sourcevalid, '/1'], [errchk_name, '/1']);
        add_line_s(sys, [sourceeof, '/1'], [errchk_name, '/2']);
        add_line_s(sys, [nobad_name, '/1'], [errchk_name, '/3']);
        add_line_s(sys, 'debug_rst/1', [delay_name, '/1']);
        add_line_s(sys, [delay_name, '/1'], [ctr_name, '/1']);
        add_line_s(sys, [errchk_name, '/1'], [ctr_name, '/2']);
        add_line_s(sys, [ctr_name, '/1'], [targetname, '/1']);
    else
        delete_block_s([sys, '/', delay_name]);
        delete_block_s([sys, '/', errchk_name]);
        delete_block_s([sys, '/', nobad_name]);
        delete_block_s([sys, '/', targetname]);
        delete_block_s([sys, '/', ctr_name]);
    end
end

function draw_packet_counter(sys, xpos, ypos, targetname, sourceeof, sourcevalid, sourceready)
    ctr_name = [targetname, '_ctr'];
    and_name = [targetname, '_and'];
    ed_name = [targetname, '_ed'];
    delay_name = [targetname, '_del'];
    draw_block = counter_enabled(sys, targetname);
    reset_latency = '1';  % One clock in the valid/EOF AND.
    if draw_block && strcmp(targetname, 'rxctr') && strcmp(pipe_no_pipe, 'pipeline')
        eof_tap = [sys, '/', sourceeof];
        if any(strcmp(get_param(eof_tap, 'MaskNames'), 'csp_latency'))
            tap_latency = get_param(eof_tap, 'csp_latency');
        else
            tap_latency = get_param(eof_tap, 'latency');
        end
        reset_latency = ['(', tap_latency, ') + 1'];
    end
    % Remove the edge detector saved by older masks before wiring the enable.
    delete_block_lines_s([sys, '/', ed_name]);
    delete_block_s([sys, '/', ed_name]);
    delete_block_lines_s([sys, '/', and_name]);
    if draw_block
        use_ready = ~isempty(sourceready);
        reuse_block(sys, delay_name, 'xbsIndex_r4/Delay', ...
            'reg_retiming', 'on', 'latency', reset_latency, ...
            'Position', [xpos ypos xpos+20 ypos+25]);
        reuse_block(sys, targetname, 'xps_library/Memory/software_register', ...
            'io_dir', 'To Processor', 'arith_types', '0', ...
            'io_delay', '1', 'bitwidths', debug_ctr_width, ...
            'sim_port', 'off', 'Position', [xpos+350 ypos xpos+400 ypos+20]);
        reuse_block(sys, and_name, 'xbsIndex_r4/Logical', ...
            'arith_type', 'Unsigned', 'logical_function', 'AND', 'inputs', num2str(2 + use_ready), ...
            'latency', '1', 'Position', [xpos+50 ypos xpos+100 ypos+45]);
        reuse_block(sys, ctr_name, 'xbsIndex_r4/Counter', ...
            'arith_type', 'Unsigned', 'n_bits', debug_ctr_width, 'explicit_period', 'Explicit', ...
            'period', '1', 'use_behavioral_HDL', 'on', 'rst', 'on', 'en', 'on', ...
            'Position', [xpos+250 ypos xpos+300 ypos+45]);
        add_line(sys, [sourceeof, '/1'], [and_name, '/1']);
        add_line(sys, [sourcevalid, '/1'], [and_name, '/2']);
        if use_ready
            add_line(sys, [sourceready, '/1'], [and_name, '/3']);
        end
        add_line_s(sys, 'debug_rst/1', [delay_name, '/1']);
        add_line_s(sys, [delay_name, '/1'], [ctr_name, '/1']);
        add_line(sys, [and_name, '/1'], [ctr_name, '/2']);
        add_line_s(sys, [ctr_name, '/1'], [targetname, '/1']);
    else
        delete_block_lines_s([sys, '/', targetname]);
        delete_block_lines_s([sys, '/', ctr_name]);
        delete_block_lines_s([sys, '/', delay_name]);
        delete_block_s([sys, '/', delay_name]);
        delete_block_s([sys, '/', and_name]);
        delete_block_s([sys, '/', targetname]);
        delete_block_s([sys, '/', ctr_name]);
    end
end

% tx counter
starty = 850;
% The raw tx_overflow gateway carries the TX FIFO's active-high TREADY.
draw_packet_counter(cursys, 400, starty, 'txctr', 'tx_end_of_frame', 'tx_valid', ...
    clear_name([cursys, '_tx_overflow']));

% tx error counter
starty = starty + 50;
draw_errorcounter(cursys, 400, starty, 'txerrctr', get_param(cursys, 'txerrctr_len'), 'tx_end_of_frame', 'tx_valid');

% tx overflow counter
starty = starty + 50;
draw_counter(cursys, 400, starty, 'txofctr', clear_name([pipe_no_pipe, '_tx_overflow']));

% tx full counter
starty = starty + 50;
draw_counter(cursys, 400, starty, 'txfullctr', clear_name([pipe_no_pipe, '_tx_afull']));

% tx valid counter
starty = starty + 50;
draw_counter(cursys, 400, starty, 'txvldctr', 'tx_valid')

% draw all the tx registers

% rx counter
starty = 130;
draw_packet_counter(cursys, 1400, starty, 'rxctr', clear_name([pipe_no_pipe, '_rx_end_of_frame']), valid_source, '');

% rx error counter
starty = starty + 50;
% draw_errorcounter(cursys, 1400, starty, 'rxerrctr', get_param(cursys, 'rxerrctr_len'), clear_name([cursys, '_rx_end_of_frame']), valid_source);
draw_errorcounter(cursys, 1400, starty, 'rxerrctr', get_param(cursys, 'rxerrctr_len'), clear_name([pipe_no_pipe, '_rx_end_of_frame']), valid_source);

% rx overflow counter
starty = starty + 50;
% draw_counter(cursys, 1400, starty, 'rxofctr', clear_name([cursys, '_rx_overrun']));
draw_counter(cursys, 1400, starty, 'rxofctr', clear_name([pipe_no_pipe, '_rx_overrun']));

% rx bad frame counter
starty = starty + 50;
% draw_counter(cursys, 1400, starty, 'rxbadctr', clear_name([cursys, '_rx_bad_frame']));
draw_counter(cursys, 1400, starty, 'rxbadctr', clear_name([pipe_no_pipe, '_rx_bad_frame']));

% rx valid counter
starty = starty + 50;
draw_counter(cursys, 1400, starty, 'rxvldctr', valid_source);

% rx eof counter
starty = starty + 50;
% draw_counter(cursys, 1400, starty, 'rxeofctr', clear_name([cursys, '_rx_end_of_frame']));
draw_counter(cursys, 1400, starty, 'rxeofctr', clear_name([pipe_no_pipe, '_rx_end_of_frame']));

% rx snapshot
forty_gbe_mask_draw_rxsnap(cursys, pipe_no_pipe, 512, valid_source);

% tx snapshot
forty_gbe_mask_draw_txsnap(cursys, pipe_no_pipe, 512);

% remove unconnected blocks
clean_blocks(cursys);

try
    incoming_latency = eval(get_param(cursys, 'input_pipeline_delay'));
catch
    incoming_latency = 0;
end
display_string = sprintf('incoming_latency=%i', incoming_latency);
set_param(cursys, 'AttributesFormatString', display_string);

end
% end
