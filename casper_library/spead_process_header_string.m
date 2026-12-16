function header_ids = spead_process_header_string(hdrstr)
    % For IDs at or above flintmax, use decimal or hex integer literals or
    % exact integer expressions such as bitshift(uint64(1), 54).
    header_ids = parse_list(clean_expression(hdrstr));
end

function expression = clean_expression(text)
    expression = strtrim(char(text));
    if ~contains(expression, {'%', '...'})
        return
    end
    % A comment leaves the newline in place (a row break inside an array).
    % An ellipsis consumes the rest of its line AND the newline as one space.
    lines = regexp(expression, '\r\n|\r|\n', 'split');
    block_depth = 0;
    for k = 1:numel(lines)
        line = lines{k};
        if strcmp(strtrim(line), '%{')
            block_depth = block_depth + 1;
            line = '';
        elseif block_depth > 0
            block_depth = block_depth - strcmp(strtrim(line), '%}');
            line = '';
        end
        separator = newline;
        pos = 1;
        while pos <= numel(line)
            if line(pos) == '%'
                line = line(1:pos-1);
                break
            elseif line(pos) == '.' && strncmp(line(pos:end), '...', 3)
                line = line(1:pos-1);
                separator = ' ';
                break
            end
            pos = quoted_end(line, pos) + 1;
        end
        lines{k} = [line, separator];
    end
    if block_depth > 0
        error('Unclosed block comment in SPEAD header ID list.');
    end
    expression = strtrim([lines{:}]);
end

function header_ids = parse_list(list)
    % Convert each entry before MATLAB can round a literal or coerce it to
    % the native class of another entry during concatenation.
    entries = split_entries(list, 'list');
    entries = entries(~cellfun(@isempty, entries));
    ids = cell(1, numel(entries));
    for ctr = 1:numel(entries)
        ids{ctr} = to_uint64(evaluate_id(entries{ctr}));
    end
    header_ids = [zeros(1, 0, 'uint64'), ids{:}];
end

function value = evaluate_id(entry)
    if ~isempty(regexp(entry, '^\+?(0[xX][0-9a-fA-F]+|[0-9]+)$', 'once'))
        value = parse_literal(entry);
        return
    end
    groups = group_ends(entry);
    if ~isempty(entry) && groups(1) == numel(entry) && entry(1) == '['
        value = parse_list(entry);
    elseif ~isempty(entry) && groups(1) == numel(entry) && entry(1) == '('
        value = evaluate_id(strtrim(entry(2:end-1)));
    else
        value = eval(rewrite_arithmetic(entry, groups));
    end
end

function groups = group_ends(expression)
    % Match complete groups and quoted strings for both the list splitter
    % and the arithmetic evaluator.
    groups = zeros(size(expression));
    stack = zeros(size(expression));
    depth = 0;
    pos = 1;
    opening = '([{';
    closing = ')]}';
    while pos <= numel(expression)
        ch = expression(pos);
        last = quoted_end(expression, pos);
        if last > pos
            groups(pos) = last;
            pos = last;
        elseif any(ch == opening)
            depth = depth + 1;
            stack(depth) = pos;
        elseif any(ch == closing)
            if depth == 0 || expression(stack(depth)) ~= opening(ch == closing)
                error('Unmatched delimiter in SPEAD header ID list.');
            end
            groups(stack(depth)) = pos;
            depth = depth - 1;
        end
        pos = pos + 1;
    end
    if depth ~= 0
        error('Unmatched delimiter in SPEAD header ID list.');
    end
end

function last = quoted_end(expression, pos)
    last = pos;
    ch = expression(pos);
    if ch == '"' || (ch == '''' && (pos == 1 || ...
            isempty(regexp(expression(pos-1), '[\w.)\]}''"]', 'once'))))
        len = regexp(expression(pos:end), '^(?:"(?:[^"]|"")*"|''(?:[^'']|'''')*'')', 'end', 'once');
        if isempty(len)
            error('Unclosed quote in SPEAD header ID list.');
        end
        last = pos + len - 1;
    end
end

function [entries, gaps] = split_entries(list, syntax)
    groups = group_ends(list);
    arguments_only = strcmp(syntax, 'arguments');
    bracketed = ~arguments_only && ~isempty(list) && list(1) == '[' && groups(1) == numel(list);
    pos = 1 + bracketed;
    stop = numel(list) - bracketed;
    cuts = [];
    gaps = {};
    while pos <= stop
        ch = list(pos);
        if groups(pos) > pos
            pos = groups(pos);
        elseif ch == ',' || (~arguments_only && ch == ';')
            cuts(end+1) = pos;
            gaps{end+1} = ch;
        elseif ~arguments_only && isspace(ch)
            last = pos;
            while last < stop && isspace(list(last+1))
                last = last + 1;
            end
            if separates_entries(list, pos, last, bracketed, groups)
                cuts(end+1) = pos;
                gaps{end+1} = list(pos:last);
            end
            pos = last;
        end
        pos = pos + 1;
    end
    boundaries = [double(bracketed), cuts, stop + 1];
    entries = cell(1, numel(boundaries) - 1);
    for ctr = 1:numel(entries)
        entries{ctr} = strtrim(list(boundaries(ctr)+1:boundaries(ctr+1)-1));
    end
    gaps{end+1} = '';
    if arguments_only && isscalar(entries) && isempty(entries{1})
        entries = {};
    end
end

function split = separates_entries(list, first, last, bracketed, groups)
    split = false;
    if first == 1 || last == numel(list)
        return
    end
    operators = '*/\^<>=&|:';
    before = list(first-1);
    after = list(last+1);
    if bracketed && any(list(first:last) == newline)
        split = true;
        return
    end
    if ~bracketed && after == '(' && ...
            ~isempty(regexp(list(1:first-1), '(?:^|[^\w.])[a-zA-Z]\w*$', 'once'))
        return
    end
    % An opening quote can start the next element, while .' is postfix.
    starts_char_vector = after == '''' && groups(last+1) > 0;
    if after == '.' && last + 2 <= numel(list)
        after = list(last+2);
    end
    if after == '~' && last + 2 <= numel(list) && list(last+2) == '='
        after = '=';
    end
    % Only MATLAB array syntax treats whitespace before an attached sign
    % as an element separator. A bare "1 +2" is arithmetic.
    binary_sign = any(after == '+-') && (~bracketed || ...
        (last + 2 <= numel(list) && isspace(list(last+2))));
    split = ~any(before == [operators, '+-~@']) && ...
            ~any(after == operators) && ~binary_sign && ...
            (after ~= '''' || starts_char_vector);
end

function code = rewrite_operand(expression)
    % Keep the native class and dimensions for the enclosing call. Read a
    % standalone wide decimal integer before MATLAB can round it to double.
    groups = group_ends(expression);
    if ~isempty(expression) && expression(1) == '(' && groups(1) == numel(expression)
        code = ['(', rewrite_operand(strtrim(expression(2:end-1))), ')'];
    elseif ~isempty(regexp(expression, '^\+?[0-9]+$', 'once')) && str2double(expression) >= flintmax
        code = sprintf('parse_literal(''%s'')', expression);
    else
        code = rewrite_arithmetic(expression, groups);
    end
end

function rewritten = rewrite_arithmetic(expression, groups)
    % Rewrite calls as MATLAB expressions. MATLAB then evaluates their
    % operands in the original scope, including inside anonymous functions.
    rewritten = '';
    start = 1;
    pos = 1;
    while pos <= numel(expression)
        ch = expression(pos);
        if ch == '['
            last = groups(pos);
            part = rewrite_native_array(expression(pos:last));
        elseif groups(pos) > pos && any(ch == ['"', ''''])
            pos = groups(pos) + 1;
            continue
        else
            token = regexp(expression(pos:end), ...
                ['^(?:[a-zA-Z_]\w*|0[xX][0-9a-fA-F]+(?:[us](?:8|16|32|64))?', ...
                '|0[bB][01]+(?:[us](?:8|16|32|64))?|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)'], ...
                'match', 'once');
            if isempty(token)
                pos = pos + 1;
                continue
            end
            last = pos + numel(token) - 1;
            if needs_checked_call(token)
                open = last + regexp(expression(last+1:end), '^\s*\(', 'end', 'once');
                if pos > 1 && expression(pos-1) == '@'
                    pos = pos - 1;
                    part = sprintf('checked_function(''%s'')', token);
                elseif ~isempty(open)
                    last = groups(open);
                    args = split_entries(expression(open+1:last-1), 'arguments');
                    args = cellfun(@rewrite_operand, args, 'UniformOutput', false);
                    part = call_expression(token, args);
                else
                    pos = last + 1;
                    continue
                end
            else
                decimal = (isstrprop(token(1), 'digit') || token(1) == '.') && ...
                    ~startsWith(lower(token), '0x') && ~startsWith(lower(token), '0b');
                if ~decimal || str2double(token) < flintmax
                    pos = last + 1;
                    continue
                end
                part = 'inexact_id()';
            end
        end
        rewritten = [rewritten, expression(start:pos-1), part];
        pos = last + 1;
        start = pos;
    end
    rewritten = [rewritten, expression(start:end)];
end

function code = call_expression(name, args)
    % Use normal function argument syntax so MATLAB retains precedence,
    % whitespace rules and short-circuiting inside each operand.
    name_arg = sprintf('''%s''', name);
    code = ['evaluate_call(', strjoin([{name_arg}, args], ', '), ')'];
end

function checked = needs_checked_call(name)
    checked = any(strcmp(name, {'uint8', 'uint16', 'uint32', 'uint64', 'int8', 'int16', ...
        'int32', 'int64', 'single', 'double', 'logical', 'cast', ...
        'cat', 'horzcat', 'vertcat', 'feval', 'builtin', 'str2func', 'eval'}));
end

function fn = checked_function(target)
    % Use the same conversion for a direct call, a name passed to feval,
    % or a function handle passed to a higher-order function.
    if isa(target, 'function_handle')
        fn = target;
        name = func2str(fn);
    else
        name = char(target);
        if isempty(regexp(name, '^[a-zA-Z]\w*(\.\w+)*$', 'once'))
            inexact_id();
        end
        fn = str2func(name);
    end
    if needs_checked_call(name)
        fn = @(varargin) evaluate_call(name, varargin{:});
    end
end

function value = evaluate_call(name, varargin)
    switch name
        case 'feval'
            fn = checked_function(varargin{1});
            value = fn(varargin{2:end});
        case 'builtin'
            if needs_checked_call(varargin{1})
                value = evaluate_call(char(varargin{1}), varargin{2:end});
            else
                value = builtin(varargin{:});
            end
        case 'str2func'
            value = checked_function(varargin{1});
        case 'eval'
            if numel(varargin) ~= 1
                inexact_id();
            end
            value = evalin('caller', rewrite_operand(clean_expression(varargin{1})));
        case 'cast'
            % Let MATLAB resolve type names, including class(...) and 'like'.
            prototype = cast(0, varargin{2:end});
            value = checked_cast(varargin{1}, class(prototype));
        case 'horzcat'
            value = checked_cat(2, varargin);
        case 'vertcat'
            value = checked_cat(1, varargin);
        case 'cat'
            value = checked_cat(varargin{1}, varargin(2:end));
        otherwise
            value = checked_cast(varargin{:}, name);
    end
end

function code = rewrite_native_array(array)
    [entries, gaps] = split_entries(array, 'list');
    rows = {};
    row = {};
    for ctr = 1:numel(entries)
        if ~isempty(entries{ctr})
            row{end+1} = rewrite_operand(entries{ctr});
        end
        if ctr == numel(entries) || any(ismember(gaps{ctr}, [';', newline]))
            if ~isempty(row)
                rows{end+1} = call_expression('horzcat', row);
                row = {};
            end
        end
    end
    code = call_expression('vertcat', rows);
end

function value = checked_cat(dim, inputs)
    if isempty(inputs)
        value = [];
        return
    end
    % Retain the original operands so we can check precisely the conversions
    % MATLAB selected for this concatenation before consuming its result.
    value = cat(dim, inputs{:});
    type = class(value);
    for ctr = 1:numel(inputs)
        if ~isa(inputs{ctr}, type) && ~isempty(inputs{ctr})
            checked_cast(inputs{ctr}, type);
        end
    end
end

function value = checked_cast(input, type)
    if isstring(input) && any(strcmp(type, {'double', 'single'}))
        % MATLAB converts string elements as numbers and char elements as
        % code units. Keep the array shape and let MATLAB parse numeric text.
        numbers = double(input);
        for k = reshape(find(abs(numbers) >= flintmax), 1, [])
            if ~exact_wide_text(input(k), numbers(k))
                inexact_id();
            end
        end
        input = numbers;
    end
    if ~(isnumeric(input) || islogical(input) || ischar(input)) || ~isreal(input)
        inexact_id();
    end
    integer_type = startsWith(type, 'int') || startsWith(type, 'uint');
    if integer_type && isfloat(input) && any(abs(input(:)) >= flintmax(class(input)))
        inexact_id();
    end
    value = feval(type, input);
    % A round trip alone misses a maximum integer rounded up to the next
    % power of two. Casting back saturates to the original maximum.
    if isinteger(input) && isfloat(value) && ...
            any(double(value(:)) >= double(intmax(class(input))) + 1)
        inexact_id();
    end
    if ~isequal(feval(class(input), value), input)
        inexact_id();
    end
end

function exact = exact_wide_text(token, number)
    % At or above flintmax the parsed double can already have lost integer bits.
    % Compare decimal digits and decimal-point position without rounding the
    % source again. This also accepts equivalent scientific notation.
    parts = regexp(erase(strtrim(char(token)), ','), ...
        '^[+-]?(?<whole>[0-9]*)(?:\.(?<fraction>[0-9]*))?(?:[eE](?<power>[+-]?[0-9]+))?$', ...
        'names', 'once');
    exact = false;
    if isempty(parts) || ~isfinite(number) || ~isreal(number)
        return
    end
    power = 0;
    if ~isempty(parts.power)
        power = str2double(parts.power);
    end
    digits = regexprep([parts.whole, parts.fraction], '^0+', '');
    converted = sprintf('%.0f', abs(number));
    exact = numel(digits) - numel(parts.fraction) + power == numel(converted) && ...
        strcmp(regexprep(digits, '0+$', ''), regexprep(converted, '0+$', ''));
end

function value = inexact_id()
    error('SPEAD:InexactHeaderID', ...
        'Enter wide SPEAD header IDs as literals or compute them using exact integer arithmetic.');
end

function value = parse_literal(token)
    base = uint64(10);
    digits = token;
    if startsWith(digits, '+')
        digits = digits(2:end);
    end
    if startsWith(lower(digits), '0x')
        digits = digits(3:end);
        base = uint64(16);
    end
    value = uint64(0);
    for digit = lower(digits)
        n = uint64(hex2dec(digit));
        if value > idivide(intmax('uint64') - n, base, 'floor')
            error('SPEAD header ID %s exceeds 64 bits.', token);
        end
        value = value * base + n;
    end
end

function ids = to_uint64(values)
    if ~(isnumeric(values) || islogical(values)) || ~isreal(values) || ...
            (~isempty(values) && ~isvector(values)) || ...
            any(~isfinite(values(:)) | values(:) < 0 | values(:) ~= fix(values(:)))
        error('SPEAD header IDs must be a list of unsigned integers.');
    end
    if isfloat(values) && any(values(:) >= flintmax(class(values)))
        inexact_id();
    end
    ids = reshape(uint64(values), 1, []);
end
