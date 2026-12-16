%Designed to convert things into strings for populating mask text boxes.
% Returns an evaluable expression for numeric arrays and preserves literal text.


function string = tostring( something, precision )

prec = 32;
if nargin > 1,
    if precision > 50,
	disp(['tostring: maximum precision when converting to string is 50 digits,',precision,' provided']);
	clog(['tostring: maximum precision when converting to string is 50 digits,',precision,' provided'], 'error');
    end
    prec = precision;
end
    
if isa(something, 'char'), 
    string = something;
    return;
end
if isnumeric(something) || islogical(something),
    original_size = size(something);
    needs_reshape = ~ismatrix(something) || (isempty(something) && ~isequal(original_size, [0 0]));
    if needs_reshape,
        something = reshape(something, 1, []);
    end
    if isa(something, 'double'),
        string = mat2str(something, prec);
    elseif isinteger(something) && any(abs(double(something(:))) >= flintmax),
        % Split wide integers into words that MATLAB literals represent exactly.
        high = bitshift(something, -32);
        low = bitand(something, cast(4294967295, class(something)));
        string = ['bitor(bitshift(', mat2str(high, 17, 'class'), ',32),', ...
                  mat2str(low, 17, 'class'), ')'];
    else,
        string = mat2str(something, prec, 'class');
    end
    if needs_reshape,
        string = ['reshape(', string, ',', mat2str(original_size), ')'];
    end
    return;
end

disp(['tostring: Data passed (', something, ') not numeric nor string']);
clog(['tostring: Data passed (', something, ') not numeric nor string'],'error')
    
