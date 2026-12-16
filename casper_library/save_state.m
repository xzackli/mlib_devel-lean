% Saves blk's new state and parameters.
%
% save_state(blk,varargin)
%
% blk = The block to check
% varargin = The things to compare.
%
% The block's UserData 'state' parameter is updated with the contents of the hash of
% varargin, and the parameters saved in the 'parameters' struct.
% the block's UserDataPersistent parameter is set to 'on'.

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

function save_state(blk, varargin)

% An optional leading cell array supplies a drawing key independently of the
% name/value pairs that must remain available to back-populated mask fields.
separate_key = ~isempty(varargin) && iscell(varargin{1});
if separate_key
  state_args = varargin{1};
  varargin = varargin(2:end);
else
  state_args = varargin;
end

% check varargin contains even number of variables
if (mod(length(varargin), 2) ~= 0), disp('save_state.m: Non-even parameter list'); return; end;
	
struct.state = [];
struct.parameters = [];

% Only save the state if blk is NOT a library block
if ~is_library_block(blk)
  struct.state = hashcell(state_args);
  % Keep the ordered, evaluated values as well as the legacy hash. The snapshot
  % is the same key list as the hash, so separate-key callers can match.
  struct.state_snapshot_version = 3;
  struct.state_snapshot = state_args;
end

% Construct struct of parameter values
for j = 1:length(varargin)/2,
	struct.parameters = setfield(struct.parameters, varargin{j*2-1}, varargin{j*2});
end

% A cache hit may still have new values for disabled mask parameters.
if separate_key && strcmp(get_param(blk,'UserDataPersistent'),'on')
  previous = get_param(blk,'UserData');
  % isequaln compares numeric values across classes. Preserve mask classes too,
  % and require same_state's typed snapshot match so a class-only key change
  % is still written.
  if isequaln(previous, struct) && same_state(blk, state_args{:}) && all(cellfun(@(name) ...
      strcmp(class(previous.parameters.(name)), class(struct.parameters.(name))), varargin(1:2:end)))
    return;
  end
end
set_param(blk,'UserData', struct);
set_param(blk,'UserDataPersistent','on');
