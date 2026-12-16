function [clean_str] = yaml_sanitize(value)

if islogical(value) && isscalar(value)
    clean_str = jsonencode(value);
elseif isnumeric(value) && isscalar(value) && isreal(value)
    if isnan(value)
        clean_str = '.nan';
    elseif value == Inf
        clean_str = '.inf';
    elseif value == -Inf
        clean_str = '-.inf';
    elseif isinteger(value)
        if value < 0
            clean_str = sprintf('%d', value);
        else
            clean_str = sprintf('%u', value);
        end
    elseif value == fix(value)
        % Hardware addresses often arrive as whole doubles from hex2dec.
        clean_str = sprintf('%.0f', value);
    else
        clean_str = jsonencode(value);
        if contains(lower(clean_str), 'e')
            clean_str = ['!!float ' clean_str];
        end
    end
elseif isempty(value) && ~ischar(value)
    clean_str = 'null';
else
    % JSON string escapes also work in a YAML double-quoted scalar.
    if ~(ischar(value) || isstring(value))
        value = num2str(value);
    end
    clean_str = jsonencode(value);
    clean_str = strrep(clean_str, char(133), '\u0085');
    clean_str = strrep(clean_str, char(8232), '\u2028');
    clean_str = strrep(clean_str, char(8233), '\u2029');
end
