function delay_complex_init(blk, varargin)
% Initialize and configure a complex delay block.
%
% delay_complex_init(blk, varargin)
%
% blk = The block to configure.
% varargin = {'varname', 'value', ...} pairs
%
% Valid varnames for this block are:
% delay = The number of samples to delay the signal by.
% n_bits = The bit width of a single real sample.
% bin_pt = The position of the binary point in a real sample.
% use_bram = 1 -> Delay in BRAM, 0 -> Delay in slices
% bram_latency = The latency of BRAM in the system.

% Declare any default values for arguments you might like.
defaults = {'n_bits', 18, 'bin_pt', 17, 'use_bram', 0, 'bram_latency', 2, 'block_version', 3};
check_mask_type(blk, 'delay_complex');

delay = get_var('delay', 'defaults', defaults, varargin{:});
n_bits = get_var('n_bits', 'defaults', defaults, varargin{:});
bin_pt = get_var('bin_pt', 'defaults', defaults, varargin{:});
use_bram = get_var('use_bram', 'defaults', defaults, varargin{:});
bram_latency = get_var('bram_latency', 'defaults', defaults, varargin{:});

exact_bram_timing = 0;
if use_bram
    [delay, bram_latency] = validate_delay_bram(delay, bram_latency);
    if delay > 0
        exact_bram_timing = [delay bram_latency];
    end
end
[cached, state_args] = same_bram_delay_state(blk, exact_bram_timing, 'defaults', defaults, varargin{:});
if cached, return, end
set_param(blk, 'UserData', []);
munge_block(blk, varargin{:});

if delay == 0
    delay_type = 'bypass';
    required = {};
elseif use_bram
    delay_type = 'delay_bram';
    required = {'DelayLen', 'bram_latency', 'use_dsp48', 'async'};
    params = {'DelayLen', 'delay', 'bram_latency', 'bram_latency', 'async', 'off'};
else
    delay_type = 'delay_slr';
    required = {'DelayLen', 'async'};
    params = {'DelayLen', 'delay', 'async', 'off'};
end

% Inspect both saved masks while their component paths are still wired.
children = [-1 -1];
renew = false(1, 2);
for component = 1:2
    child = getSimulinkBlockHandle(sprintf('%s/delay%d', blk, component));
    children(component) = child;
    if child ~= -1
        renew(component) = delay == 0 || ~strcmp(get_param(child, 'MaskType'), delay_type) || ...
            ~all(ismember(required, get_param(child, 'MaskNames')));
    end
end

set_param([blk, '/c_to_ri'], 'n_bits', num2str(n_bits), 'bin_pt', num2str(bin_pt));
% Keep the public ports and their converter lines, including renamed ports.
disconnect_component_inputs([blk, '/ri_to_c']);
for component = 1:2
    port = num2str(component);
    name = ['delay', port];
    child = [blk, '/', name];
    child_handle = children(component);
    if child_handle ~= -1
        disconnect_component_inputs(child_handle);
        if renew(component)
            delete_block(child_handle);
            child_handle = -1;
        end
    end

    if delay == 0
        add_line(blk, ['c_to_ri/', port], ['ri_to_c/', port]);
        continue;
    end

    y = 25 + 70*(component-1);
    position = [160 y 205 y+40];
    if child_handle == -1
        child_handle = add_block(['casper_library_delays/', delay_type], child);
    end
    % Setting DelayLen can redraw ports, and munge_block skips library blocks.
    if strcmp(get_param(child_handle, 'StaticLinkStatus'), 'resolved')
        set_param(child_handle, 'LinkStatus', 'inactive');
    end
    set_param(child_handle, 'Position', position, params{:});
    if use_bram
        delay_bram_init(child, 'DelayLen', delay, 'bram_latency', bram_latency, ...
            'use_dsp48', get_param(child, 'use_dsp48'), 'async', 'off');
    else
        delay_slr_init(child, 'DelayLen', delay, 'async', 'off');
    end
    add_line(blk, ['c_to_ri/', port], [name, '/1']);
    add_line(blk, [name, '/1'], ['ri_to_c/', port]);
end

% Set attribute format string (block annotation)
annotation=sprintf('depth = %d\n%s', delay, delay_type);
set_param(blk,'AttributesFormatString',annotation);
save_state(blk, state_args{:});

end

function disconnect_component_inputs(block)
ports = get_param(block, 'PortHandles');
for port = ports.Inport(:).'
    line = get_param(port, 'Line');
    if line ~= -1
        delete_line(line);
    end
end
end
