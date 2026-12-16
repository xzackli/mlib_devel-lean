function match = same_state_exact(blk, varargin)
% Keep same_state's mask validation and library handling. On a hash hit,
% compare every evaluated argument and the defaults recorded by save_state.
match = same_state(blk, varargin{:});
if ~match, return, end

saved = get_param(blk, 'UserData');
if ~isfield(saved, 'parameters') || ~isstruct(saved.parameters) || ...
    numel(fieldnames(saved.parameters)) ~= numel(varargin)/2
  match = false;
  return;
end
for i = 1:2:numel(varargin)
  name = varargin{i};
  value = varargin{i+1};
  if ~isfield(saved.parameters, name) || ...
      ~strcmp(class(saved.parameters.(name)), class(value)) || ...
      ~isequaln(saved.parameters.(name), value)
    match = false;
    return;
  end
end
end
