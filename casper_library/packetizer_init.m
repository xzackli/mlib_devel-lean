function packetizer_init(blk, varargin)

defaults = {'draw_version', 1};

check_mask_type(blk, 'packetizer');

sout_width = get_var('sout_width', 'defaults', defaults, varargin{:});
pin_width = get_var('pin_width', 'defaults', defaults, varargin{:});
fifo_depth = get_var('fifo_depth', 'defaults', defaults, varargin{:});
total_words = get_var('total_words', 'defaults', defaults, varargin{:});
[pin_width, sout_width, words_per_cycle] = serializer_widths(pin_width, sout_width);
if words_per_cycle < 2
    error('Packetizer requires at least two serial words per parallel word');
end

if same_state_exact(blk, 'defaults', defaults, varargin{:}), return, end
disp('Running mask script for block: packetizer')
munge_block(blk, varargin{:});

% Set Sub-block Parameters
%=========================
% total words/words per cycle in the fsm
set_param([blk, '/control_fsm'], 'defparams', ['{''data_per_word'',', num2str(words_per_cycle-1) ', ''n_words'', ' num2str(total_words-1), ' }']);

% data_counter/shift_counter width
set_param([blk, '/shift_counter'], 'n_bits', num2str( ceil(log2(words_per_cycle-1))+1 ) );
set_param([blk, '/data_counter'], 'n_bits', num2str( ceil(log2(total_words-1))+1) );

% set fifo depth
set_param([blk, '/data_buffer'], 'depth', fifo_depth);

% set parameters in 'parallel_to_serial_converter'
set_param([blk, '/parallel_to_serial_converter'], ...
    'sout_width', sprintf('%.0f', sout_width), 'pin_width', sprintf('%.0f', pin_width));

clean_blocks(blk);
fmtstr = sprintf('Parallel Input Width: %d\nSerial Output Width: %d', pin_width, sout_width);
set_param(blk, 'AttributesFormatString', fmtstr);
save_state(blk, 'defaults', defaults, varargin{:});