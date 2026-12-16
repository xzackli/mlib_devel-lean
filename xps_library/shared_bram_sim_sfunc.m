function shared_bram_sim_sfunc(block)
%MSFUNTMPL_BASIC A Template for a Level-2 MATLAB S-Function
%   The MATLAB S-function is written as a MATLAB function with the
%   same name as the S-function. Replace 'msfuntmpl_basic' with the 
%   name of your S-function.
%
%   It should be noted that the MATLAB S-function is very similar
%   to Level-2 C-Mex S-functions. You should be able to get more
%   information for each of the block methods by referring to the
%   documentation for C-Mex S-functions.
%
%   Copyright 2003-2010 The MathWorks, Inc.

%%
%% The setup method is used to set up the basic attributes of the
%% S-function such as ports, parameters, etc. Do not add any other
%% calls to the main body of the function.
%%
setup(block);

%endfunction

%% Function: setup ===================================================
%% Abstract:
%%   Set up the basic characteristics of the S-function block such as:
%%   - Input ports
%%   - Output ports
%%   - Dialog parameters
%%   - Options
%%
%%   Required         : Yes
%%   C-Mex counterpart: mdlInitializeSizes
%%
function setup(block)

% Register number of ports
block.NumInputPorts  = 3;
block.NumOutputPorts = 1;

% Setup port properties to be inherited or dynamic
block.SetPreCompInpPortInfoToDynamic;
block.SetPreCompOutPortInfoToDynamic;

% Override input port properties
% address
block.InputPort(1).Dimensions = 1;
block.InputPort(1).DatatypeID = 1;  % single
block.InputPort(1).Complexity = 'Real';
block.InputPort(1).DirectFeedthrough = false;

% data
block.InputPort(2).Dimensions = 1;
block.InputPort(2).DatatypeID = 0;  % double
block.InputPort(2).Complexity = 'Real';
block.InputPort(2).DirectFeedthrough = false;

% write-enable
block.InputPort(3).Dimensions = 1;
block.InputPort(3).DatatypeID = 8;  % boolean
block.InputPort(3).Complexity = 'Real';
block.InputPort(3).DirectFeedthrough = false;

% Override output port properties
% output data
block.OutputPort(1).Dimensions = 1;
block.OutputPort(1).DatatypeID = 0; % double
block.OutputPort(1).Complexity = 'Real';

% Register parameters
block.NumDialogPrms     = 3;
% Depth and read latency determine the compiled DWork dimensions.
block.DialogPrmsTunable = {'Nontunable', 'Nontunable', 'Tunable'};

% Register sample times
%  [0 offset]            : Continuous sample time
%  [positive_num offset] : Discrete sample time
%
%  [-1, 0]               : Inherited sample time
%  [-2, 0]               : Variable sample time
block.SampleTimes = [-1 0];

% Specify the block simStateCompliance. The allowed values are:
%    'UnknownSimState', < The default setting; warn and assume DefaultSimState
%    'DefaultSimState', < Same sim state as a built-in block
%    'HasNoSimState',   < No sim state
%    'CustomSimState',  < Has GetSimState and SetSimState methods
%    'DisallowSimState' < Error out when saving or restoring the model sim state
block.SimStateCompliance = 'DefaultSimState';

%% -----------------------------------------------------------------
%% The MATLAB S-function uses an internal registry for all
%% block methods. You should register all relevant methods
%% (optional and required) as illustrated below. You may choose
%% any suitable name for the methods and implement these methods
%% as local functions within the same file. See comments
%% provided for each function for more information.
%% -----------------------------------------------------------------

block.RegBlockMethod('InitializeConditions', @InitializeConditions);
block.RegBlockMethod('Start', @Start);
block.RegBlockMethod('Outputs', @Outputs);     % Required
bus = bram_bus(block.BlockHandle);
if strcmp(bus, 'axi')
    block.RegBlockMethod('PostPropagationSetup', @SetupAxiDwork);
else
    block.RegBlockMethod('PostPropagationSetup', @SetupMaskDwork);
end
if strcmp(bus, 'wishbone')
    block.RegBlockMethod('Update', @UpdateReadFirst);
else
    % Standalone and AXI simulations historically return the new word on a write.
    block.RegBlockMethod('Update', @UpdateWriteFirst);
end
block.RegBlockMethod('Derivatives', @Derivatives);
block.RegBlockMethod('Terminate', @Terminate); % Required

%end setup

function bus = bram_bus(blk)
    model = bdroot(getfullname(blk));
    platforms = find_system(model, 'FollowLinks', 'on', 'LookUnderMasks', 'all', 'Tag', 'xps:xsg');
    if isempty(platforms)
        bus = 'standalone';
        return
    elseif numel(platforms) > 1
        error('casper:SharedBramPlatform', 'Multiple XSG platforms found in model "%s".', model);
    end
    hw_parts = strsplit(get_param(platforms{1}, 'hw_sys'), ':');
    root = fileparts(fileparts(mfilename('fullpath')));
    loader = fullfile(root, 'jasper_library', 'casper_platform.py');
    quote = char(39);
    shell_quote = @(arg) [quote, strrep(arg, quote, [quote, '"', quote, '"', quote]), quote];
    interpreters = jasper_python_candidates();
    for n = 1:numel(interpreters)
        command = sprintf('%s -E -B %s %s 2>&1', shell_quote(interpreters{n}), ...
            shell_quote(loader), shell_quote(hw_parts{1}));
        [status, result] = system(command);
        % The probe returns 69 for a missing parser. The shell returns 126
        % or 127 when it cannot start the interpreter.
        python_unavailable = ismember(status, [69 126 127]);
        if ~python_unavailable
            break
        end
    end
    if python_unavailable
        error('casper:SharedBramPython', 'Shared BRAM platform lookup requires Python with PyYAML. Tried %s. %s', ...
            strjoin(interpreters, ', '), strtrim(result));
    end
    if status ~= 0
        error('casper:SharedBramPlatform', 'Could not resolve Shared BRAM platform "%s": %s', hw_parts{1}, strtrim(result));
    end
    if strcmp(strtrim(result), '1')
        bus = 'axi';
    elseif strcmp(strtrim(result), '0')
        bus = 'wishbone';
    else
        error('casper:SharedBramPlatform', 'Unexpected bus probe result for "%s": %s', hw_parts{1}, strtrim(result));
    end

function interpreters = jasper_python_candidates()
    venv = getenv('VIRTUAL_ENV');
    if isempty(venv)
        venv = getenv('CASPER_PYTHON_VENV_ON_START');
    end
    if isempty(venv)
        interpreters = {'python', 'python3'};
    else
        executable = fullfile(venv, 'bin', 'python');
        if ~exist(executable, 'file')
            executable = fullfile(venv, 'bin', 'python3');
        end
        interpreters = {executable};
    end

%%
%% PostPropagationSetup:
%%   Functionality    : Setup work areas and state variables. Can
%%                      also register run-time methods here
%%   Required         : No
%%   C-Mex counterpart: mdlSetWorkWidths
%%
function SetupAxiDwork(block)
    % xml2vhdl generates a one-cycle user port, independent of the mask flags.
    DoPostPropSetup(block, 1);

function SetupMaskDwork(block)
    % The mask latency includes the synchronous memory read.
    DoPostPropSetup(block, block.DialogPrm(2).Data);

function DoPostPropSetup(block, latency)
    block.NumDworks = 2;

    depth_bits = block.DialogPrm(1).Data;

    depth = pow2(depth_bits);
    block.Dwork(1).Name            = 'mem_storage';
    block.Dwork(1).Dimensions      = depth;
    block.Dwork(1).DatatypeID      = 0;      % double
    block.Dwork(1).Complexity      = 'Real'; % real
    block.Dwork(1).UsedAsDiscState = true;

    block.Dwork(2).Name            = 'read_pipeline';
    block.Dwork(2).Dimensions      = latency;
    block.Dwork(2).DatatypeID      = 0;      % double
    block.Dwork(2).Complexity      = 'Real'; % real
    block.Dwork(2).UsedAsDiscState = true;


%%
%% InitializeConditions:
%%   Functionality    : Called at the start of simulation and if it is 
%%                      present in an enabled subsystem configured to reset 
%%                      states, it will be called when the enabled subsystem
%%                      restarts execution to reset the states.
%%   Required         : No
%%   C-MEX counterpart: mdlInitializeConditions
%%
function InitializeConditions(block)

%end InitializeConditions


%%
%% Start:
%%   Functionality    : Called once at start of model execution. If you
%%                      have states that should be initialized once, this 
%%                      is the place to do it.
%%   Required         : No
%%   C-MEX counterpart: mdlStart
%%
function Start(block)
    block.Dwork(1).Data = block.DialogPrm(3).Data;
    block.Dwork(2).Data = zeros(block.Dwork(2).Dimensions, 1);
%end Start

%%
%% Outputs:
%%   Functionality    : Called to generate block outputs in
%%                      simulation step
%%   Required         : Yes
%%   C-MEX counterpart: mdlOutputs
%%
function Outputs(block)
    block.OutputPort(1).Data = block.Dwork(2).Data(end);
% end Outputs

%%
%% Update:
%%   Functionality    : Called to update discrete states
%%                      during simulation step
%%   Required         : No
%%   C-MEX counterpart: mdlUpdate
%%
function UpdateReadFirst(block)
    Update(block, true);

function UpdateWriteFirst(block)
    Update(block, false);

function Update(block, read_first)
    raw_addr = block.InputPort(1).Data;
    depth = double(block.Dwork(1).Dimensions);
    if isa(raw_addr, 'single') && double(raw_addr) == depth && depth > flintmax('single')
        % The saved single port can round the final zero-based address up to depth.
        addr = depth;
    else
        addr = double(raw_addr) + 1;
    end
    sample = block.Dwork(1).Data(addr);
    if block.InputPort(3).Data == 1
        block.Dwork(1).Data(addr) = block.InputPort(2).Data;
        if ~read_first
            sample = block.Dwork(1).Data(addr);
        end
    end
    pipeline = block.Dwork(2).Data;
    pipeline(2:end) = pipeline(1:end-1);
    pipeline(1) = sample;
    block.Dwork(2).Data = pipeline;
% end Update

%%
%% Derivatives:
%%   Functionality    : Called to update derivatives of
%%                      continuous states during simulation step
%%   Required         : No
%%   C-MEX counterpart: mdlDerivatives
%%
function Derivatives(block)

%end Derivatives

%%
%% Terminate:
%%   Functionality    : Called at the end of simulation for cleanup
%%   Required         : Yes
%%   C-MEX counterpart: mdlTerminate
%%
function Terminate(block)

%end Terminate

