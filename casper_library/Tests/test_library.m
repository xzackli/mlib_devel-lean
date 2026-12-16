% function test_library(varargin)
%
% varargin = {'varname', 'value', ...} pairs
%
% Valid varnames for this block are:
% tests_file - The file containing the module components to test
% test_type = Type of test to run ('all', library 'section', individual 'unit')
% subsection = Name of section when testing library subsection or section containing unit
% block = Name of individual block to run unit tests for

function test_library(varargin)

defaults = {'tests_file', 'tester_input.txt', 'test_type', 'unit', ...
 'subsection', 'Misc', 'block', 'adder_tree', 'stop_first_fail', 'on' };

tests_file = get_var('tests_file', 'defaults', defaults, varargin{:});
test_type = get_var('test_type', 'defaults', defaults, varargin{:});
subsection = get_var('subsection', 'defaults', defaults, varargin{:});
block = get_var('block', 'defaults', defaults, varargin{:});
stop_first_fail = get_var('stop_first_fail', 'defaults', defaults, varargin{:});

%variables used to track number of failures and lines ignored
passed = 0;
failed = 0;
ignore = 0;

fid = fopen(tests_file);
if (fid == -1),
    fprintf(['File "', tests_file, '" not found in local directory.\n']);
    return
end

file_cleanup = onCleanup(@() fclose(fid));

%libraries needing to be loaded expected on first line of tests_file
libs_raw = fgetl(fid);
linenum = 1;
if ~ischar(libs_raw),
    disp(['Libraries to load expected on first line of ',tests_file]);
    return;
end

%go through string getting libraries
idx = 1;
libs = {};
[lib, remainder] = strtok(libs_raw);
while length(lib) ~= 0,
  libs{idx} = lib;
  idx = idx+1;
  [lib, remainder] = strtok(remainder);
end;

% Include libraries loaded indirectly by load_system or a simulation callback.
initial_libs = loaded_libraries();
lib_cleanup = onCleanup(@() close_new_libraries(initial_libs));

%load the appropriate libraries
for lib_idx = 1:length(libs),
  lib_name = libs{lib_idx};
  if (exist(lib_name, 'file') ~= 4),
      disp(['Library ', lib_name, ' not accessible. Aborting...\n']);
      return
  else
      [~, model_name] = fileparts(lib_name);
      if strcmp(model_name, 'casper_library') && ~bdIsLoaded(model_name)
          % The parent's PostLoadFcn closes and regenerates both children.
          for child = {'casper_library_bus', 'casper_library_downconverter'}
              name = child{1};
              if bdIsLoaded(name) && strcmp(get_param(name, 'Dirty'), 'on')
                  error('casper:test:DirtyLibrary', 'Save or close the modified %s before running tests.', name);
              end
          end
      end
      warning('off', 'Simulink:SL_LoadMdlParameterizedLink')
      load_system(lib_name);
      fprintf([lib_name, ' loaded\n']);
  end
end

%search for subsection to test
if ~strcmp(test_type, 'all'),
    comment = ' ';
    token = ' ';
    sec = ' ';

    %start of subsection demarcated with % # <subsection name>, keep searching till found
    while (~strcmp(comment, '%') || ~strcmp(token, '#') || ~strcmp(sec, subsection)),
        line = fgetl(fid);
        linenum = linenum + 1;
        if ~ischar(line),
            fprintf(['Error reading from file ',tests_file ,', or end of file before subsection ',subsection,' found.\n']);
            return
        end
        [comment, remainder] = strtok(line);
        [token, remainder] = strtok(remainder);
        [sec, remainder] = strtok(remainder);
    end
    fprintf(['Begining of test subsection ', subsection, ' found at line ', num2str(linenum),'\n']);

    blk = ' ';
    section = ' ';
    if strcmp(test_type, 'unit') || strcmp(test_type, 'section from block'),
      %search for tests for block specified until end of section or block found
      while ~((strcmp(blk, '%') && strcmp(section, '#')) || strcmp(blk, block)),
          line = fgetl(fid);
          linenum = linenum + 1;
          if ~ischar(line),
              fprintf(['Error reading from file ',tests_file ,', or end of file before block ',block,' or end of section ',subsection,' found.\n']);
              return
          end
          [blk, remainder] = strtok(line);
          [section, remainder] = strtok(remainder);
      end

      %if found end of section without finding block
      if(~strcmp(blk, block)),
        fprintf(['End of subsection ',subsection,' found on line ',num2str(linenum), ' without test for block ',block,'\n']);
        return;
      else
        fprintf(['Unit test(s) for block ', block,' found on line ', num2str(linenum),'\n']);
      end
    end
end

% Unit and section-from-block searches already consumed the matching row.
if strcmp(test_type, 'all') || strcmp(test_type, 'section'),
  line = fgetl(fid);
  linenum = linenum+1;
end

fprintf('\n');
%run tests
while ischar(line),

    %read in the block to be tested and the model file
    [blk, remainder] = strtok(line);
    [libloc, remainder] = strtok(remainder);
    [model, remainder] = strtok(remainder);

    %found end of section to be tested and not testing everything
    if (~strcmp(test_type, 'all') && strcmp(blk, '%') && strcmp('#', libloc)),
        fprintf(['End of test subsection ', subsection, ' found at line ', num2str(linenum), '.']);
        break;
    end

    if isempty(blk) || blk(1) == '%',
        line = fgetl(fid);
        linenum = linenum + 1;
        continue;
    end

    if strcmp(test_type, 'unit') && ~strcmp(blk, block)
        fprintf(['End of tests for ', block, ' found at line ', num2str(linenum), '.']);
        break;
    end

    source_found = false;
    target_found = false;
    owned_model = [];
    [~, model_name] = fileparts(model);
    if isempty(libloc) || isempty(model)
        fprintf('Expected a library block path and test model on line %d: %s\n', linenum, line);
    elseif bdIsLoaded(model_name)
        fprintf('Model %s is already loaded. Skipping line %d.\n', model_name, linenum);
    elseif (exist(model, 'file') ~= 4),
        fprintf(['Model file ''', model, '.mdl'' does not exist.\n']);
    else
        try
            source_found = ~isempty(find_system(libloc, 'SearchDepth', 0, 'Type', 'block'));
            if source_found
                warning('off', 'Simulink:SL_LoadMdlParameterizedLink')
                owned_model = load_system(model);
                thisblk = find_system(model_name, 'SearchDepth', 1, 'Regexp', 'on', ...
                    'Name', ['^', regexptranslate('escape', blk), '\d*$']);
                thisblk(strcmp(thisblk, model_name)) = []; % Exclude the diagram itself.
                target_found = numel(thisblk) == 1;
                if ~target_found
                    fprintf('Expected one top-level %s block in %s, found %d.\n', blk, model, numel(thisblk));
                end
            else
                fprintf('Library block %s not found.\n', libloc);
            end
        catch setup_error
            fprintf('Block lookup failed: %s\n', setup_error.message);
            if source_found && isempty(owned_model) && bdIsLoaded(model_name)
                % A load callback can fail after opening the diagram.
                owned_model = get_param(model_name, 'Handle');
            end
        end
    end

    err = ~(source_found && target_found);
    if ~err
        try
          pos = get_param(thisblk{1}, 'Position');
          replacement = [model_name, '/', blk, '1'];
          add_block(libloc, replacement);
          %read in block parameters
          vars = {};
          i = 0;
          [name, remainder] = get_token(remainder);
          [value, remainder] = get_token(remainder);
          while (~isempty(name) && ~isempty(value)),
              fprintf(['setting ', name, ' to ', value, '\n']);
              vars{(i*2)+1} = ['', name, ''];
              vars{(i*2)+2} = value;

              %if are dealing with Configurable Subsystem
              if strcmp('BlockChoice', name),
                fprintf('Reconfigurable subsystem detected. Unable to do those.\n');
                err = 1;
              end

              [name, remainder] = get_token(remainder);
              [value, remainder] = get_token(remainder);
              i = i + 1;
          end

          if ~err
              set_mask(replacement, vars{:});
              delete_block(thisblk{1});
              set_param(replacement, 'Position', pos);
          end
        catch setup_error
            fprintf('Error setting up %s: %s\n', model, setup_error.message);
            err = 1;
        end
    end

    if ~err
        try
            [err, matched] = simulate_and_compare(model);
        catch sim_error
            close_owned_model(model_name, owned_model);
            rethrow(sim_error);
        end
    end

    if err
        fprintf('Ignoring line %d.\n', linenum);
        ignore = ignore + 1;
    elseif matched
        fprintf([model, ' passed\n']);
        passed = passed + 1;
    else
        fprintf('%s failed, line %d. Output and reference files differ.\n', model, linenum);
        failed = failed + 1;
        if strcmp(stop_first_fail, 'on')
            % Leave this row's model loaded for inspection.
            break;
        end
    end

    close_owned_model(model_name, owned_model);
    if err && strcmp(stop_first_fail, 'on')
        break;
    end
    line = fgetl(fid);
    linenum = linenum + 1;
end

fprintf('\n\n');
fprintf(['lines ignored: ', num2str(ignore), '\n']);
fprintf(['tests passed: ', num2str(passed), '\n']);
fprintf(['tests failed: ', num2str(failed), '\n']);
if (failed || ignore),
    fprintf('Please see output for more details.\n');
end
end

function [err, matched] = simulate_and_compare(model)
    err = true;
    matched = false;
    reference_file = [model, '_reference.mat'];
    output_file = fullfile(pwd, [model, '_output.mat']);
    if exist(output_file, 'file') == 2
        delete(output_file);
    end
    fprintf(['simulating ', model, ' ...\n']);
    sim(model);

    if exist(reference_file, 'file') ~= 2
        fprintf('Reference file %s not found.\n', reference_file);
        return;
    end
    if exist(output_file, 'file') ~= 2
        fprintf('Simulation output file %s not found.\n', output_file);
        return;
    end
    ref_s = load(reference_file);
    out_s = load(output_file);
    if ~isfield(ref_s, 'reference')
        fprintf('Variable ''reference'' not found in %s.\n', reference_file);
        return;
    end
    if ~isfield(out_s, 'output')
        fprintf('Variable ''output'' not found in %s.\n', output_file);
        return;
    end
    a = ref_s.reference;
    b = out_s.output;
    matched = strcmp(class(a), class(b)) && ...
        isequaln(real(a), real(b)) && isequaln(imag(a), imag(b));
    err = false;
end

function close_owned_model(name, handle)
    if ~isempty(handle) && bdIsLoaded(name) && get_param(name, 'Handle') == handle
        close_system(handle, 0);
    end
end

function libs = loaded_libraries()
    libs = find_system('SearchDepth', 0, 'Type', 'block_diagram', 'BlockDiagramType', 'library');
end

function close_new_libraries(initial_libs)
    acquired = setdiff(loaded_libraries(), initial_libs);
    for i = 1:numel(acquired)
        if bdIsLoaded(acquired{i})
            close_system(acquired{i}, 0);
        end
    end
end
