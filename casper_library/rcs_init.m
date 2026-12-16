% Embed revision control info into gateware
%
% rcs_init(blk, varargin)
%
% blk = The block to be configured.
% varargin = {'varname', 'value', ...} pairs
%
% Valid varnames for this block are:
% app_src = Revision source for application (git, svn, timestamp)
% lib_src = Revision source for libraries (git, svn, timestamp)

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Center for Astronomy Signal Processing and Electronics Research           %
%   http://seti.ssl.berkeley.edu/casper/                                      %
%   Copyright (C) 2010 Andrew Martens (meerKAT)                               %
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

function rcs_init(blk, varargin),

  clog('entering rcs_init', 'trace');

  check_mask_type(blk, 'rcs');
  munge_block(blk, varargin);


  defaults = { 'app_src', 'timestamp', 'lib_src', 'timestamp'};
  app_src = get_var('app_src', 'defaults', defaults, varargin{:});
  lib_src = get_var('lib_src', 'defaults', defaults, varargin{:});

  system_os = determine_os();

  % application info

  app_path = get_param(bdroot(blk), 'FileName');
  if isempty(app_path),
    disp('rcs_init: Model must be saved to get revision info for it, using current time as revision');
    app_src = 'timestamp';
  else,
    [app_dir, app_name, app_ext] = fileparts(app_path);
    app_file = [app_name, app_ext];
    if isempty(app_dir),
      app_dir = pwd;
    end
  end

  app_revision = 0;
  app_dirty = 1;
  if strcmp(app_src, 'svn') == 1 || strcmp(app_src, 'git') == 1,
    [app_result, app_revision, app_dirty] = get_revision_info(system_os, app_src, app_dir, app_file);
    if app_result ~= 0,
      disp('rcs_init: Failed to get revision info for application from specified source, will use timestamp');
      app_src = 'timestamp';
    end
  end

  app_timestamp = 0;
  if isempty(app_path),
    [app_timestamp_result, app_timestamp] = get_current_time();
  else,
    [app_timestamp_result, app_timestamp] = get_timestamp(app_path);
  end
  if app_timestamp_result ~= 0,
    fprintf('rcs_init: Could not read modification time for "%s"; using timestamp zero.\n', app_path);
  end

  %set up application registers
  result = set_registers(blk, 'app', app_src, app_timestamp, app_revision, app_dirty);
  if result ~= 0,
    disp('rcs_init: Failed to set application registers');
  end 

  % libraries info
  path = getenv('MLIB_DEVEL_PATH'); %the new path to the CASPER libraries
  if isempty(path),
    path = getenv('MLIB_ROOT'); %the older path to CASPER libraries
  end
  if isempty(path), %neither paths give us anything
    disp('rcs_init: MLIB_DEVEL_PATH or MLIB_ROOT must be defined in your system, using current time as revision');
    lib_src = 'timestamp';
  end
  
  lib_dir = path;

  lib_revision = 0;
  lib_dirty = 1;
  if strcmp(lib_src, 'svn') == 1 || strcmp(lib_src, 'git') == 1,
    [lib_result, lib_revision, lib_dirty] = get_revision_info(system_os, lib_src, lib_dir, '');
    if lib_result ~= 0,
      disp('rcs_init: Failed to get revision info for libraries from specified source, will use current time as timestamp');
      lib_src = 'timestamp';
    else

    end
  end

  lib_timestamp = 0;
  [lib_timestamp_result, lib_timestamp] = get_current_time();
  if lib_timestamp_result ~= 0,
    disp('rcs_init: Failed to get timestamp for libraries. No revision info possible!');
  end

  %set up application registers
  result = set_registers(blk, 'lib', lib_src, lib_timestamp, lib_revision, lib_dirty);
  if result ~= 0,
    disp('rcs_init: Failed to set library registers');
  end 

  clog('exiting rcs_init', 'trace');

end

function [result] = set_registers(blk, section, info_type, timestamp, revision, dirty)

  result = 1;

  if strcmp(info_type, 'git'), 
    clog(sprintf('%s revision :%x dirty :%d', section, revision, dirty),'rcs_init_debug');   
  elseif strcmp(info_type, 'svn'), 
    clog(sprintf('%s revision :%d dirty :%d', section, revision, dirty),'rcs_init_debug');   
  end
  clog(sprintf('%s timestamp :%s', section, num2str(timestamp,10)),'rcs_init_debug');   

  % set up mux and revision type
  if strcmp(info_type, 'timestamp'),
    const = 1;
    type = 0;
  elseif strcmp(info_type, 'git'),
    type = 0;
    const = 0;
  elseif strcmp(info_type, 'svn'),
    const = 0;
    type = 1;
  end
  set_param([blk, '/', section, '_type'], 'const', num2str(const));
  
  % timestamp
  % blank out most sig bit so fits in 31 bits, valid till 
  set_param([blk, '/', section, '_timestamp'], 'const', num2str(bitset(uint32(timestamp),32,0))); 

  % revision info
  set_param([blk, '/', section, '_rcs_type'], 'const', num2str(type));
  if strcmp(info_type, 'git'),
    rev = sprintf('hex2dec(''%x'')',revision);
  else
    rev = num2str(revision);
  end
 
  set_param([blk, '/', section, '_revision'], 'const', rev);
  set_param([blk, '/', section, '_dirty'], 'const', num2str(dirty));
  
  result = 0;
end

% returns current time in number of seconds since epoch
function [result, timestamp] = get_current_time()
  timestamp = round(posixtime(datetime('now', 'TimeZone', 'UTC')));
  result = 0;
end

function [result, timestamp] = get_timestamp(path)
  result = 1;
  timestamp = 0;
  try
    target = java.io.File(path);
    options = javaArray('java.nio.file.LinkOption', 0);
    mtime = java.nio.file.Files.getLastModifiedTime(target.toPath(), options);
    timestamp = floor(double(mtime.toMillis()) / 1000);
    result = 0;
  catch err
    clog(sprintf('rcs_init: could not stat "%s": %s', path, err.message), 'error');
  end
end

function [system_os] = determine_os()
  if ispc
    system_os = 'windows';
  elseif isunix
    system_os = 'unix';
  else
    system_os = 'unknown';
  end

  clog([system_os,' system detected'],'rcs_init_debug');
end

function [result, revision, dirty] = get_revision_info(system_os, rev_sys, dir, file),

  result = 1; %tough crowd
  revision = 0;
  dirty = 1;

  if strcmp(rev_sys, 'git') == 1 ,
    if strcmp(system_os,'windows') == 1,
      %TODO git in windows
      disp('rcs_init: can''t handle git in Windows yet');
      clog('rcs_init: can''t handle git in Windows yet','error');
    elseif strcmp(system_os,'unix') == 1,
      git = ['git --literal-pathspecs -C ', shell_quote(dir)];
      pathspec = ' --';
      if ~isempty(file),
        pathspec = [pathspec, ' ', shell_quote(file)];
      end

      [status, output] = system([git, ' log -1 --format=%H', pathspec]);
      hash = regexp(strtrim(output), '^[0-9a-f]{7,}$', 'match', 'once');
      if status ~= 0 || isempty(hash),
        fprintf('rcs_init: git log failed for "%s": %s\n', fullfile(dir, file), output);
        return;
      end

      [status, output] = system([git, ' status --porcelain=v1 --untracked-files=no --ignore-submodules=untracked', pathspec]);
      if status ~= 0,
        fprintf('rcs_init: git status failed for "%s": %s\n', fullfile(dir, file), output);
        return;
      end

      revision = uint32(hex2dec(hash(1:7)));
      dirty = ~isempty(output);
      result = 0;

    else
      disp(['rcs_init: unrecognised os ',system_os]);
    end
  elseif strcmp(rev_sys, 'svn') == 1,
    target = fullfile(dir, file);
    if strcmp(system_os,'windows') == 1,
      % TortoiseSVN accepts a file or directory as its working-copy target.
      [status, output] = system(['SubWCRev.exe "', target, '"']);
      token = regexp(output, 'Updated to revision (\d+)', 'tokens', 'once');
      if isempty(token),
        token = regexp(output, 'Last committed at revision (\d+)', 'tokens', 'once');
      end
      if status ~= 0 || isempty(token),
        fprintf('rcs_init: SubWCRev.exe failed for "%s": %s\n', target, output);
        return;
      end
      revision = str2double(token{1});
      dirty = contains(output, 'Local modifications');
      clog(['tortoiseSVN revision :',num2str(revision),' dirty: ',num2str(dirty)],'rcs_init_debug');
      result = 0;
    elseif strcmp(system_os, 'unix'),
      % A trailing peg delimiter also permits literal @ characters in the path.
      svn_target = [' -- ', shell_quote([target, '@']), ' 2>&1'];
      [status, output] = system(['LC_ALL=C svn info', svn_target]);
      token = regexp(output, '(?m)^Revision: (\d+)$', 'tokens', 'once');
      if status ~= 0 || isempty(token),
        fprintf('rcs_init: svn info failed for "%s": %s\n', target, output);
        return;
      end

      [status, output] = system(['LC_ALL=C svn status --quiet', svn_target]);
      if status ~= 0 || ~isempty(regexp(output, '(?m)^svn:', 'once')),
        fprintf('rcs_init: svn status failed for "%s": %s\n', target, output);
        return;
      end

      revision = str2double(token{1});
      % SVN status columns 1, 2 and 7 describe item, property and tree changes.
      % A lock token and other administrative flags alone do not mark a build dirty.
      dirty = ~isempty(regexp(output, '(?m)^(?:[ACDMR!~].{6}|.[MC].{5}|.{6}C)[ \t]', 'once'));
      result = 0;

    else
      disp(['rcs_init: unrecognised os ',system_os]);
    end 

  else  
    disp(['rcs_init: unrecognised revision system ', rev_sys]);
    clog(['rcs_init: unrecognised revision system ', rev_sys], 'error');
  end %revision system

  return; 
end

function quoted = shell_quote(value)
  quote = char(39);
  quoted = [quote, strrep(value, quote, [quote '"' quote '"' quote]), quote];
end
