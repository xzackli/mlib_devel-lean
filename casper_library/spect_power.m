function spect_power( bitwidth, add_latency, mult_latency, mode, n_inputs )
%SPECT_POWER Generates a block which computes the magnitude squared 
% of a n_inputs complex numbers
% Behavioral lane outputs are unsigned with 2*bitwidth bits and
% 2*(bitwidth-1) fractional bits.

bitwidth = mask_integer(bitwidth, 'bitwidth', 'positive');
if strcmp(mode, 'dsp48e') && bitwidth > 18
    error('casper:PowerDsp48eBitWidth', 'DSP48E power requires components of at most 18 bits.');
end
if strcmp(mode, 'behavioral')
    add_latency = mask_integer(add_latency, 'add_latency', 'nonnegative');
    mult_latency = mask_integer(mult_latency, 'mult_latency', 'nonnegative');
end

sync_in = xInport('sync_in');
sync_out = xOutport('sync_out');
data_inports = {};
data_outports = {};
for k = 0:n_inputs-1
   data_inports{k+1} = xInport(['din_', num2str(k)]);
   data_outports{k+1} = xOutport(['dout_', num2str(k)]);
end

sync_delay = 0;
if strcmp(mode, 'dsp48e')
    sync_delay = 4;
    for k=1:n_inputs
        power_dsp48e_config.source = str2func('power_dsp48e');
        power_dsp48e_config.name = ['power', num2str(k)];
        power_dsp48e_config.depend = {'power_dsp48e.m'};
        power_block_k = xBlock( power_dsp48e_config, ...
            {bitwidth}, ...
            {data_inports{k} }, ...
            {data_outports{k}});
    end   
elseif strcmp(mode, 'behavioral')
    sync_delay = add_latency + mult_latency;    
    for k=1:n_inputs
        power_config.source = str2func('power_behav');
        power_config.name = ['power', num2str(k)];
        power_config.depend = {'power_behav.m'}; 
        power_block_k = xBlock( power_config, ...
            {bitwidth, add_latency, mult_latency}, ...
            {data_inports{k} }, ...
            {data_outports{k}});        
    end    
end
delay_source = resolve_xblock_source({'xbsBasic_r4', 'xbsMemory_r4'}, 'Delay');
sync_delay_block = xBlock( struct('source', delay_source, 'name', 'sync_delay'), ...
    struct('latency', sync_delay), ...
    {sync_in}, ...
    {sync_out});
end

function source = resolve_xblock_source(libraries, name)
source = name;
for k = 1:numel(libraries)
    try
        load_system(libraries{k});
        path = [libraries{k} '/' name];
        if getSimulinkBlockHandle(path) ~= -1
            source = path;
            return
        end
    catch
        % Try the next library before falling back to the legacy bare name.
    end
end
end
