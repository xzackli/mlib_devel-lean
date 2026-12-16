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

function [] = gen_block_file(compile_dir, output_fname, sys)
% Output the parameters of all xps-tagged blocks to the text file
% "peripherals.txt" so that they can be parsed by the rest of the toolflow

%if no system name is supplied, use gcs
if nargin > 2
    % load model file
    fprintf('Loading model: %s\n', sys);
    load_system(sys);
end

this_sys = bdroot;

% get system generator version. There are some small differences in the
% netlists generated depending on version

xlver = str2double(xilinx.environment.getversion('sysgen'));

% search for blocks in the system
xps_blks        = find_system(this_sys, 'FollowLinks', 'on', 'LookUnderMasks', 'all', 'RegExp', 'on',      'Tag', '^xps:');
xps_xsg_blks    = find_system(this_sys, 'FollowLinks', 'on', 'LookUnderMasks', 'all',                    'Tag', 'xps:xsg');

% % before we progress any further, force all the yellow block init scripts to
% % run, so that port names are correct. If the user has already run "update
% % diagram" they will already be right. If they haven't any changes to block
% % names may not have propagated to the underlying gateways. Rather than
% % forcing an update of the whole model, we just read and set a value of the
% % block to force the re-init.
% % TODO: To save time, only run this on blocks with bad gateway names
% disp 'Forcing yellow block intialization scripts'
% for n = 1:length(xps_blks)
%     block_params = get_param(xps_blks{n}, 'DialogParameters');
%     fields = fieldnames(block_params);
%     val = get_param(xps_blks{n}, fields{1});
%     set_param(xps_blks{n}, fields{1}, val)
% end 

gwi_name = 'Gateway In Block';
gwo_name = 'Gateway Out Block';

sysgen_blk      = find_system(this_sys, 'FollowLinks', 'on', 'LookUnderMasks', 'all', 'SearchDepth', 1,   'Tag', 'genX');
casper_blks     = find_system(this_sys, 'FollowLinks', 'on', 'LookUnderMasks', 'all', 'RegExp', 'on',      'Tag', '^casper:');
gateway_ins     = find_system(this_sys, 'FollowLinks', 'on', 'LookUnderMasks', 'all',     'MaskType', gwi_name);
gateway_outs    = find_system(this_sys, 'FollowLinks', 'on', 'LookUnderMasks', 'all',     'MaskType', gwo_name);
disregards      = find_system(this_sys, 'FollowLinks', 'on', 'LookUnderMasks', 'all',                    'Tag', 'discardX');

% parents of disregard blocks -- i.e., blocks we should ignore
dummy_parents = {};
for ctr = 1 : numel(disregards)
    dummy_parents{ctr} = get_param(disregards{ctr}, 'Parent');
end

% check for improper xps or casper block names
for ctr = 1 : numel(xps_blks)
    if any(isstrprop(xps_blks{ctr}, 'wspace'))
        error('Block name can not contain whitespace: space, tab, newline, or carriage return - %s', xps_blks{ctr});
    end
end
for ctr = 1 : numel(casper_blks)
    if any(isstrprop(casper_blks{ctr}, 'wspace'))
        error('Block name can not contain whitespace: space, tab, newline, or carriage return - %s', casper_blks{ctr});
    end
end

if length(xps_xsg_blks) ~= 1
    error('There has to be exactly 1 XPS_XSG block on each chip level (sub)system (Is the current system the correct one ?)');
end

if length(sysgen_blk) == 1
    xsg_blk = sysgen_blk{1};
else
    error('XPS_xsg block must be on the same level as the Xilinx SysGen block. Have you put a XSG block in you design, and is the current system the correct one?');
end

% comb for gateway in blocks that aren't part of a yellow block
gateways_blk = find_system(this_sys, 'FollowLinks', 'on', 'LookUnderMasks', 'all', 'masktype', gwi_name);
for i = 1:length(gateways_blk)
    found_xps_tag = 0;
    parent = get_param(gateways_blk(i), 'parent');
    gw_parent = parent;

    while ~strcmp(parent, '')
        parent_tag = char(get_param(parent, 'tag'));
        if ~isempty(regexp(parent_tag, '^xps:', 'ONCE'))
            found_xps_tag = 1;
            break
        end
        parent = get_param(parent, 'parent');
    end

    if found_xps_tag == 0
        disregard_blocks = find_system(gw_parent, 'FollowLinks', 'on', 'LookUnderMasks', 'all', 'masktype', 'Xilinx Disregard Subsystem For Generation');
        if isempty(disregard_blocks)
            error(['Xilinx input gateways cannot be used in a design. Only XPS GPIO blocks should be used. Problem gateway in subsystem:' gateways_blk{i}]);
        end
    end
end

simulink_path   = pwd;
% check paths
if ~isempty(strfind(simulink_path, ' '))
    warndlg(['Working directory ', simulink_path, ' has a space in the pathname. This can cause problems with some of the tools. Please change your working directory.']);
    error('Working directory has a space in the pathname.');
end

delay_widths = exception_delay_widths(this_sys, xps_blks);

% Stage the document beside the cache so a failed export preserves the
% previous complete file, including when validation fails mid-document.
output_dir = fileparts(output_fname);
if isempty(output_dir)
    output_dir = pwd;
end
if exist(output_fname, 'dir') == 7
    error('Expected an output file, got directory %s.', output_fname);
end
[fid, message] = fopen(tempname(output_dir), 'w');
if fid == -1
    error('Could not stage %s: %s', output_fname, message);
end
pending = fopen(fid);
cleanup = onCleanup(@() discard_pending_output(fid, pending));

fprintf(fid, 'format_version: 1\nyellow_blocks:\n');
tags = cellfun(@(block) get_param(block, 'Tag'), xps_blks, 'UniformOutput', false);
has_rfdc = any(strcmp(tags, 'xps:rfdc'));
for n = 1:length(xps_blks)
    % Save all the user specified parameters ('DialogParameters')
    % as well as the tag name, which identifies the block to the rest
    % of the toolflow
    block_params = get_param(xps_blks{n}, 'DialogParameters');
    fields = fieldnames(block_params);
    mask_names = get_param(xps_blks{n}, 'MaskNames');
    mask_styles = get_param(xps_blks{n}, 'MaskStyles');
    tag = tags{n};
    fprintf(fid, '  %s:\n', yaml_sanitize(xps_blks{n}));
    fprintf(fid, '    name: %s\n', yaml_sanitize(get_param(xps_blks{n}, 'Name')));
    fprintf(fid, '    fullpath: %s\n', yaml_sanitize(xps_blks{n}));
    fprintf(fid, '    tag: %s\n', yaml_sanitize(tag));
    if delay_widths(n) > 0
        fprintf(fid, '    delay_width: %d\n', delay_widths(n));
    end
    for m = 1:length(fields)
        field = fields{m};
        name = field;
        style = mask_styles(strcmp(mask_names, field));
        try
            if strcmp(xps_blks{n}, xps_xsg_blks{1}) && any(strcmp(name, {'clk_rate', 'sample_period'}))
                timing_value = platform_timing_value(xps_blks{n}, name);
                if has_rfdc && strcmp(name, 'clk_rate')
                    % Match the MHz label produced by update_axis_clk_label.
                    fprintf(fid, '    rfdc_clk_label: %s\n', num2str(round(timing_value, 3)));
                end
                val = sprintf('%.17g', timing_value);
                fprintf(fid, '    %s: %s\n', name, val);
                continue;
            else
                val = eval_param(xps_blks{n}, fields{m});
            end
        catch exp
            error('ERROR: %s\n\nblock(%s) param(%s) could not be evaluated.\n', exp.message, xps_blks{n}, field);
        end
        % Jasper checks these integer IP settings against the evaluated mask
        % value. Default num2str precision can turn a near-integer into an integer.
        if (isnumeric(val) || islogical(val)) && ...
                ((strcmp(tag, 'xps:vla_dts') && strcmp(fields{m}, 'mux_factor_bits')) || ...
                 (strcmp(tag, 'xps:rfdc') && endsWith(fields{m}, '_nco_phase')))
            val = mat2str(val, 17);
            fprintf(fid, '    %s: %s\n', field, val);
            continue;
        elseif strcmp(tag, 'xps:sw_reg') && strcmp(field, 'init_val') && ...
                strcmp(get_param(xps_blks{n}, 'io_dir'), 'From Processor')
            if ischar(val) || isstring(val)
                val = hex2dec(val);
            end
            if islogical(val), val = double(val); end
            validateattributes(val, {'numeric'}, {'scalar', 'real', 'integer', 'nonnegative', '<=', double(intmax('uint32'))}, ...
                'gen_block_file', [xps_blks{n}, ' init_val']);
            val = uint32(val);
        elseif strcmp(tag, 'xps:ddr4') && strcmp(field, 'width')
            % The DDR4 mask stores its selected width as unevaluated text.
            if ischar(val) || isstring(val)
                val = str2double(val);
            end
            validateattributes(val, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'positive'}, ...
                'gen_block_file', [xps_blks{n}, ' width']);
        elseif any(strcmp(style, 'checkbox'))
            val = strcmp(val, 'on');
        elseif (ischar(val) || isstring(val)) && any(startsWith(style, 'popup')) && ...
                ~isempty(regexp(val, '^[+-]?\d+(\.\d+)?$', 'once'))
            % Numeric popup choices have historically been read as numbers.
            val = str2double(val);
        end
        fprintf(fid, '    %s: %s\n', field, yaml_sanitize(val));
    end
end 

% Running in IP mode breaks included black boxes
% Setting to run in HDL mode until the resulting path
% issue can be fixed.

RUN_IP=1;

if RUN_IP==1
    % Add The IP which sysgen is about to build. We could do this through
    % a child IP YellowBlock of the xsg yellow block, but simulink knows
    % where the IP is going to get created. YellowBlocks don't
    % (aren't supposed to?) know what the sysgen compile directory was.
    fprintf(fid, '  sysgen_ip:\n');
    fprintf(fid, '    %s: %s\n', 'name', 'sysgen_ip');
    fprintf(fid, '    %s: %s\n', 'fullpath', yaml_sanitize([this_sys, '/sysgen_ip']));
    fprintf(fid, '    %s: %s\n', 'tag', 'xps:ip');
    fprintf(fid, '    %s: %s\n', 'lib_path', yaml_sanitize([compile_dir, '/sysgen']));
    fprintf(fid, '    %s: %s\n', 'ip_name', yaml_sanitize(this_sys));
end

% Write the names of all ports
% Maybe in future also include data types, but these are not trivially available
% from the gateway out block parameters, which inherit type.

fprintf(fid, '\nuser_modules:\n');

if RUN_IP==1
    fprintf(fid, '  %s:\n', [bdroot, '_ip']);
else
    fprintf(fid, '  %s:\n', bdroot);
end

% explicitly add clock and clock enable ports, and give their names so that
% the rest of the toolflow handles them properly.
if xlver > 14.7
    fprintf(fid, '    clock: clk\n');
else
    fprintf(fid, '    clock: clk_1\n');
    fprintf(fid, '    clock_enable: ce_1\n');
end
fprintf(fid, '    ports:\n');

for n = 1:length(gateway_ins)
    if ~any(strcmp(dummy_parents, get_param(gateway_ins{n}, 'Parent')))
        get_param(gateway_ins{n}, 'Name');
        fprintf(fid, '      - %s\n', get_param(gateway_ins{n}, 'Name'));
    end
end 

for n = 1:length(gateway_outs)
    % if the gateway out is tagged to not be an HDL port, ignore it.
    if strcmp(get_param(gateway_outs{n}, 'hdl_port'), 'on')
        found_xps_tag = 0;
        parent = get_param(gateway_outs{n}, 'parent');
        while ~strcmp(parent, '')
            parent_tag = char(get_param(parent, 'tag'));
            if ~isempty(regexp(parent_tag, '^xps:', 'ONCE'))
                found_xps_tag = 1;
            end
            parent = get_param(parent, 'parent');
        end
        if found_xps_tag
            if ~any(strcmp(dummy_parents, get_param(gateway_outs{n}, 'Parent')))
                fprintf(fid, '      - %s\n', get_param(gateway_outs{n}, 'Name'));
            end
        end
    end
end 

% Write the paths of any custom IP that needs to be added to the project before the final compile.
% Expand relative paths for easy location of the files later.
% Vivado puts the compiled vhd netlist in a different place than earlier
% sysgen versions, so accommodate for that here.

if RUN_IP==0
    fprintf(fid, '    sources:\n');
end

xlver = str2double(xilinx.environment.getversion('sysgen'));
if xlver > 14.7
    if RUN_IP==0
        fprintf(fid, sprintf('      - %s\n', [compile_dir '/sysgen/hdl_netlist/' bdroot '.srcs/sources_1/imports/sysgen']));
        fprintf(fid, sprintf('      - %s\n', [compile_dir '/sysgen/hdl_netlist/' bdroot '.srcs/sources_1/ip/*.coe']));
        fprintf(fid, sprintf('      - %s\n', [compile_dir '/sysgen/hdl_netlist/' bdroot '.srcs/sources_1/ip/*/*.xci']));
        fprintf(fid, sprintf('      - %s\n', [compile_dir '/sysgen/hdl_netlist/' bdroot '.srcs/sources_1/imports/sysgen/*.mem']));
    else        
        fprintf(fid, '    sources: []'); % Include SysGen compile as IP, via xsg YellowBlock
    end
else
    if RUN_IP==0
        fprintf(fid, sprintf('      - %s\n', [compile_dir '/sysgen/' bdroot '.vhd']));
        fprintf(fid, sprintf('      - %s\n', [compile_dir '/sysgen/*.ngc']));
    else
        error('Non-Vivado compiles are not supported!')
    end
end

[message, errnum] = ferror(fid);
if errnum ~= 0
    error('Could not write %s: %s', output_fname, message);
end
if fclose(fid) ~= 0
    error('Could not close staged output for %s.', output_fname);
end
[published, message] = movefile(pending, output_fname, 'f');
if ~published
    error('Could not publish %s: %s', output_fname, message);
end
end

function discard_pending_output(fid, pending)
% A closed identifier returns an empty name. A reused one may name another file.
if strcmp(fopen(fid), pending)
    fclose(fid);
end
if exist(pending, 'file') == 2
    delete(pending);
end
end

function widths = exception_delay_widths(sys, blocks)
% The HDL lookup must know the complete output width before matching pins.
widths = zeros(size(blocks));
exceptions = find(strcmp(get_param(blocks, 'Tag'), 'xps:exception_constr'));
if isempty(exceptions)
    return;
end
active = {'False Path Constraint', 'Multicycle Constraint'};
exceptions = exceptions(ismember(get_param(blocks(exceptions), 'constraint_type'), active));
if isempty(exceptions)
    return;
end

feval(sys, [], [], [], 'compile');
cleanup = onCleanup(@() feval(sys, [], [], [], 'term'));
for n = reshape(exceptions, 1, [])
    delay = find_system(blocks{n}, 'SearchDepth', 1, 'FollowLinks', 'on', ...
        'LookUnderMasks', 'all', 'MaskType', 'Delay Block');
    if numel(delay) ~= 1
        error('Expected one Delay block in timing exception %s.', blocks{n});
    end
    types = get_param(delay{1}, 'CompiledPortDataTypes');
    sizes = get_param(delay{1}, 'CompiledPortWidths');
    datatype = types.Outport{1};
    switch lower(datatype)
        case {'boolean', 'bool', 'xbool'}
            bits = 1;
        case 'single'
            bits = 32;
        case 'double'
            bits = 64;
        otherwise
            % SysGen Fix/UFix encode word length and optional binary point.
            fixed = regexpi(datatype, '^[us]?fix_(\d+)(?:_-?\d+)?$', 'tokens', 'once');
            floating = regexpi(datatype, '^xfloat_(\d+)_(\d+)$', 'tokens', 'once');
            if ~isempty(fixed)
                bits = str2double(fixed{1});
            elseif ~isempty(floating)
                % The significand includes the implicit leading bit. For
                % XFloat_8_24 the 32 HDL bits are sign, 8 exponent, 23 fraction.
                bits = str2double(floating{1}) + str2double(floating{2});
            else
                try
                    numeric_type = fixdt(datatype);
                    bits = numeric_type.WordLength;
                catch
                    error('Unsupported Delay output data type "%s" in timing exception %s.', datatype, blocks{n});
                end
            end
    end
    widths(n) = bits * sizes.Outport(1);
    validateattributes(widths(n), {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'positive'}, ...
        'gen_block_file', [blocks{n}, ' Delay output width']);
end
end

