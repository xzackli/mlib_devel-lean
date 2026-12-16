% Create a tree of adders.
%
% adder_tree_init(blk, varargin)
%
% blk = The block to be configured.
% varargin = {'varname', 'value', ...} pairs
%
% Valid varnames for this block are:
% n_inputs = Number of inputs
% csp_latency = Latency per adder (legacy key: latency)

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Center for Astronomy Signal Processing and Electronics Research           %
%   http://seti.ssl.berkeley.edu/casper/                                      %
%   Copyright (C) 2006 David MacMahon, Aaron Parsons                          %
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

function adder_tree_init(blk,varargin)

clog('entering adder_tree_init', 'trace');
check_mask_type(blk, 'adder_tree');

defaults = {
    'n_inputs', 3, ...
    'csp_latency', 1, ....
    'first_stage_hdl', 'off', ...
    'adder_imp', 'Fabric', ...
    'dvalid_en','off',...
    'floating_point', 'off', ...
    'float_type', 'single', ...
    'exp_width', 8, ...
    'frac_width', 24, ...  
    };

  n_inputs          = get_var('n_inputs', 'defaults', defaults, varargin{:});
  latency           = get_var('csp_latency', 'defaults', defaults, varargin{:});
  supplied_keys = varargin(1:2:end);
  if ~any(strcmp('csp_latency', supplied_keys)) && any(strcmp('latency', supplied_keys))
      latency = get_var('latency', varargin{:});
  end
  first_stage_hdl   = get_var('first_stage_hdl', 'defaults', defaults, varargin{:});
  adder_imp         = get_var('adder_imp', 'defaults', defaults, varargin{:});
  dvalid_en         = get_var('dvalid_en', 'defaults', defaults, varargin{:});
  floating_point    = get_var('floating_point', 'defaults', defaults, varargin{:});
  float_type        = get_var('float_type', 'defaults', defaults, varargin{:});
  exp_width         = get_var('exp_width', 'defaults', defaults, varargin{:});
  frac_width        = get_var('frac_width', 'defaults', defaults, varargin{:});     


hw_selection = adder_imp;

if strcmp(adder_imp,'on'), 
  first_stage_hdl = 'on'; 
end
if strcmp(adder_imp, 'Behavioral'),
  behavioral = 'on';
  hw_selection = 'Fabric';
else, 
  behavioral = 'off';
end

if islogical(n_inputs)
    n_inputs = double(n_inputs);
end
validateattributes(n_inputs, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'integer', 'positive', '<=', flintmax}, mfilename, 'n_inputs');
n_inputs = double(n_inputs);
if islogical(latency)
    latency = double(latency);
end
validateattributes(latency, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'integer', 'nonnegative', '<=', flintmax}, mfilename, 'csp_latency');
latency = double(latency);
dvalid_en = strcmp(dvalid_en, 'on') || ...
    ((isnumeric(dvalid_en) || islogical(dvalid_en)) && isscalar(dvalid_en) && dvalid_en == 1);
floating_point = strcmp(floating_point, 'on') || ...
    ((isnumeric(floating_point) || islogical(floating_point)) && isscalar(floating_point) && floating_point == 1);
custom_float = floating_point && (strcmp(float_type, 'custom') || isequal(float_type, 2));
if custom_float
    width_limit = double(intmax('int32'));
    if islogical(exp_width)
        exp_width = double(exp_width);
    end
    validateattributes(exp_width, {'numeric'}, ...
        {'scalar', 'real', 'finite', 'integer', 'positive', '<=', width_limit}, mfilename, 'exp_width');
    if islogical(frac_width)
        frac_width = double(frac_width);
    end
    validateattributes(frac_width, {'numeric'}, ...
        {'scalar', 'real', 'finite', 'integer', 'positive', '<=', width_limit}, mfilename, 'frac_width');
    exp_width = double(exp_width);
    frac_width = double(frac_width);
    % PG060 non-standard wordlengths for the floating AddSub. A singleton
    % only asserts the packed width and never instantiates the operator.
    if n_inputs > 1
        validateattributes(exp_width, {'numeric'}, {'>=', 4, '<=', 16}, mfilename, 'exp_width');
        validateattributes(frac_width, {'numeric'}, {'>=', 4, '<=', 64}, mfilename, 'frac_width');
        if exp_width < ceil(log2(frac_width + 3)) + 1
            error('casper:adder_tree:ExponentWidth', ...
                'The exponent is too narrow to normalize a sum with this fraction width.');
        end
    end
    lane_width = exp_width + frac_width;
else
    frac_width = 24;
end

state_args = {'defaults', defaults, 'adder_tree_draw_version', 5, 'draw_version', 3, varargin{:}};
if same_state(blk, state_args{:}), return, end
clog('adder_tree_init: post same_state', 'trace');
munge_block(blk, varargin{:});

% Pairing leaves at each level takes ceil(log2(N)) stages, zero for N=1.
stages = nextpow2(n_inputs);
total_latency = stages * latency;

delete_lines(blk);

% Reuse existing active Inports and remove obsolete ones before numbering.
data_names = cell(1, n_inputs);
for i = 1:n_inputs
    data_names{i} = sprintf('din%d', i);
end
input_names = [{'sync'}, data_names];
if dvalid_en
    input_names = [{'dv_in'}, input_names];
end
existing_inputs = find_system(blk, 'LookUnderMasks', 'all', 'SearchDepth', 1, 'BlockType', 'Inport');
for i = 1:numel(existing_inputs)
    if ~any(strcmp(get_param(existing_inputs{i}, 'Name'), input_names))
        delete_block(existing_inputs{i});
    end
end

adder_enable = 'off';
delay_enable = 'off';
if dvalid_en
    if latency > 0
        adder_enable = 'on';
        delay_enable = 'on';
    end
    reuse_block(blk, 'dv_in', 'built-in/inport', 'Position', [30 30 60 45]);
end
reuse_block(blk, 'sync', 'built-in/inport', 'Position', [30 10 60 25]);
for i = 1:n_inputs
    reuse_block(blk, data_names{i}, 'built-in/inport', 'Position', [30 i*40+20 60 35+40*i]);
end
for i = 1:numel(input_names)
    inport = [blk, '/', input_names{i}];
    port = num2str(i);
    if ~strcmp(get_param(inport, 'Port'), port)
        set_param(inport, 'Port', port);
    end
end

% Sync advances on the same clocks as the adder stages.
reuse_block(blk, 'sync_out', 'built-in/outport', 'Position', [30+(stages+1)*100 10 60+(stages+1)*100 25], ...
    'Port', '1');
if total_latency == 0
    add_line(blk, 'sync/1', 'sync_out/1');
    if dvalid_en
        reuse_block(blk, 'dv_term', 'built-in/Terminator', 'Position', [80 30 100 50]);
        add_line(blk, 'dv_in/1', 'dv_term/1');
    end
else
    reuse_block(blk, 'sync_delay', 'xbsIndex_r4/Delay', ...
        'latency', num2str(total_latency), 'reg_retiming', 'on', 'en', delay_enable, ...
        'Position', [80 10 110 40]);
    add_line(blk, 'sync/1', 'sync_delay/1');
    if strcmp(delay_enable, 'on')
        add_line(blk, 'dv_in/1', 'sync_delay/2');
    end
    add_line(blk, 'sync_delay/1', 'sync_out/1');
end

reuse_block(blk, 'dout', 'built-in/outport', 'Position', [30+(stages+1)*100 40 60+(stages+1)*100 55], ...
    'Port', '2');

if floating_point
    float_inputs = cell(1, n_inputs);
    for i = 1:n_inputs
        source = [data_names{i}, '/1'];
        y = i*40+20;
        if custom_float
            % Test the packed width independently of the incoming fixed-point type.
            raw_name = sprintf('raw%d', i);
            assert_name = sprintf('width%d', i);
            assert_output = 'on';
            if stages == 0
                assert_output = 'off';
            end
            reuse_block(blk, raw_name, 'xbsIndex_r4/Reinterpret', ...
                'force_arith_type', 'on', 'arith_type', 'Unsigned', ...
                'force_bin_pt', 'on', 'bin_pt', '0', 'Position', [75 y 95 y+15]);
            reuse_block(blk, assert_name, 'xbsIndex_r4/Assert', ...
                'assert_type', 'on', 'type_source', 'Explicitly', ...
                'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
                'n_bits', num2str(lane_width), 'bin_pt', '0', ...
                'output_port', assert_output, 'Position', [105 y 125 y+15]);
            add_line(blk, source, [raw_name, '/1']);
            add_line(blk, [raw_name, '/1'], [assert_name, '/1']);
            source = [assert_name, '/1'];
        end
        if stages > 0
            reint_name = sprintf('reint%d', i);
            reuse_block(blk, reint_name, 'xbsIndex_r4/Reinterpret', ...
                'force_arith_type', 'on', 'arith_type', 'Floating-point', ...
                'force_bin_pt', 'on', 'bin_pt', num2str(frac_width), ...
                'Position', [135 y 155 y+15]);
            add_line(blk, source, [reint_name, '/1']);
            float_inputs{i} = [reint_name, '/1'];
        end
    end

    % If nothing to add, pass the packed input through unchanged.
    if stages==0
        add_line(blk,'din1/1','dout/1');
    else
        % Make adder tree
        cur_n = n_inputs;
        stage = 0;
        blk_cnt = 0;
        blks = {};
        while cur_n > 1,
            n_adds = floor(cur_n / 2);
            n_dlys = mod(cur_n, 2);
            cur_n = n_adds + n_dlys;
            prev_blks = blks;
            blks = {};
            stage = stage + 1;
            for j=1:cur_n,
                blk_cnt = blk_cnt + 1;
                if j <= n_adds,
                    addr = ['addr',num2str(blk_cnt)];
                    blks{j} = addr;
                    reuse_block(blk, addr, 'xbsIndex_r4/AddSub', ...
                        'latency', num2str(latency), ...
                        'use_behavioral_HDL', behavioral, 'hw_selection', hw_selection, ...
                        'pipelined', 'on', 'use_rpm', 'on', 'en', adder_enable, ...
                        'Position', [30+stage*100 j*80-40 70+stage*100 j*80+20]);

                    if strcmp(adder_enable, 'on')
                        add_line(blk, 'dv_in/1', [addr, '/3'], 'autorouting', 'on');
                    end

                    if stage == 1,
                        set_param([blk,'/',addr], 'use_behavioral_HDL', first_stage_hdl);

                        add_line(blk, float_inputs{2*j-1}, [addr,'/1']);
                        add_line(blk, float_inputs{2*j}, [addr,'/2']);
                    else,
                        add_line(blk,[prev_blks{2*j-1},'/1'],[addr,'/1']);
                        add_line(blk,[prev_blks{2*j},'/1'],[addr,'/2']);
                    end
                else,
                    dly = ['dly',num2str(blk_cnt)];
                    blks{j} = dly;
                    reuse_block(blk, dly, 'xbsIndex_r4/Delay', ...
                        'latency', num2str(latency), 'en', delay_enable, ...
                        'reg_retiming', 'on', ...
                        'Position', [30+stage*100 j*80-40 70+stage*100 j*80+20]);
                    if strcmp(delay_enable, 'on')
                        add_line(blk, 'dv_in/1', [dly, '/2'], 'autorouting', 'on');
                    end
                    if stage == 1,
                        add_line(blk,float_inputs{2*j-1},[dly,'/1']);
                    else,
                        add_line(blk,[prev_blks{2*j-1},'/1'],[dly,'/1']);
                    end
                end
            end
        end
            % Insert reinterpret block
            reuse_block(blk, 'reint_out', 'xbsIndex_r4/Reinterpret', ...
            'force_arith_type', 'on', ...
            'arith_type', 'Unsigned', ...
            'force_bin_pt', 'on', ...
            'bin_pt',num2str(0), ...
            'Position', [100 200 120 220]);
            
            add_line(blk, [blks{1},'/1'], ['reint_out','/1']);
            add_line(blk,['reint_out','/1'],['dout/1']);
    end
    
    
    
    
else
    % If nothing to add, connect in to out
    if stages==0
        add_line(blk,'din1/1','dout/1');
    else
        % Make adder tree
        cur_n = n_inputs;
        stage = 0;
        blk_cnt = 0;
        blks = {};
        while cur_n > 1,
            n_adds = floor(cur_n / 2);
            n_dlys = mod(cur_n, 2);
            cur_n = n_adds + n_dlys;
            prev_blks = blks;
            blks = {};
            stage = stage + 1;
            for j=1:cur_n,
                blk_cnt = blk_cnt + 1;
                if j <= n_adds,
                    addr = ['addr',num2str(blk_cnt)];
                    blks{j} = addr;
                    reuse_block(blk, addr, 'xbsIndex_r4/AddSub', ...
                        'latency', num2str(latency), ...
                        'use_behavioral_HDL', behavioral, 'hw_selection', hw_selection, ...
                        'pipelined', 'on', 'use_rpm', 'on', 'en', adder_enable, ...
                        'Position', [30+stage*100 j*80-40 70+stage*100 j*80+20]);
                    
                    if strcmp(adder_enable, 'on')
                        add_line(blk, 'dv_in/1', [addr, '/3'], 'autorouting', 'on');
                    end
                    
                    if stage == 1,
                        set_param([blk,'/',addr], 'use_behavioral_HDL', first_stage_hdl);
                        add_line(blk,['din',num2str((j*2-1)),'/1'],[addr,'/1']);
                        add_line(blk,['din',num2str((j*2)),'/1'],[addr,'/2']);
                    else,
                        add_line(blk,[prev_blks{2*j-1},'/1'],[addr,'/1']);
                        add_line(blk,[prev_blks{2*j},'/1'],[addr,'/2']);
                    end
                else,
                    dly = ['dly',num2str(blk_cnt)];
                    blks{j} = dly;
                    reuse_block(blk, dly, 'xbsIndex_r4/Delay', ...
                        'latency', num2str(latency), 'en', delay_enable, ...
                        'reg_retiming', 'on', ...
                        'Position', [30+stage*100 j*80-40 70+stage*100 j*80+20]);
                    if strcmp(delay_enable, 'on')
                        add_line(blk, 'dv_in/1', [dly, '/2'], 'autorouting', 'on');
                    end
                    if stage == 1,
                        add_line(blk,['din',num2str((j*2-1)),'/1'],[dly,'/1']);
                    else,
                        add_line(blk,[prev_blks{2*j-1},'/1'],[dly,'/1']);
                    end
                end
            end
        end
        add_line(blk,[blks{1},'/1'],['dout/1']);
    end
end


% When finished drawing blocks and lines, remove all unused blocks.
clean_blocks(blk);

% Set attribute format string (block annotation)
annotation=sprintf('latency %d', total_latency);
set_param(blk,'AttributesFormatString',annotation);

save_state(blk, state_args{:});  % Save and back-populate mask parameter values

clog('exiting adder_tree_init', 'trace');
