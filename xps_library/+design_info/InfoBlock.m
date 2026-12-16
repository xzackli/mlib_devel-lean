classdef InfoBlock
    %REGISTER Summary of this class goes here
    %   Detailed explanation goes here

    properties
        % simulink-specific data
        block;          % the full path of this info block
        parent_block;   % in which (sub)system is this block found?
        parent_tag;
        info;
    end

    methods
        function obj = InfoBlock(varargin)
            if nargin == 0,
                return
            elseif nargin == 1,
                obj = obj.load_from_block(varargin{1});    
            elseif nargin == 4,
                obj.block = varargin{1};
                obj.info = varargin{2};
                obj.parent_block = varargin{3};
                obj.parent_tag = varargin{4};
            else
                error('Wrong number of arguments supplied. Need 1 or 4, got %i.', nargin);
            end
        end

        function obj = load_from_block(obj, blockname)
            tag = get_param(blockname, 'Tag');
            if strcmp(tag, 'casper:info'),
                obj.parent_block = get_param(blockname, 'Parent');
                obj.parent_tag = get_param(get_param(blockname, 'Parent'), 'Tag');
                obj.info = get_param(blockname, 'info');
                obj.block = blockname;
            else
                error('Only defined for casper:info.');
            end
        end

        function node = to_xml_node(obj, xml_dom)
            % Return an XML info node object representation of this
            % InfoBlock.
            node = xml_dom.createElement('info');
            node.setAttribute('param', regexprep(obj.block, '.*/', ''));
            node.setAttribute('value', obj.info);
            node.setAttribute('owner', design_info.strip_system_from_name(obj.parent_block));
            node.setAttribute('owner_tag', obj.parent_tag);
        end
        
        function rstr = to_table_row(obj)
            % Return the InfoBlock information in string form for the
            % information table.
            fields = {design_info.strip_system_from_name(obj.parent_block), obj.parent_tag, ...
                regexprep(obj.block, '.*/', ''), obj.info};
            fields = cellfun(@design_info.InfoBlock.table_field, fields, 'UniformOutput', false);
            rstr = [strjoin(fields, char(9)), newline];
        end
    end

    methods (Static, Access = private)
        function value = table_field(value)
            % The supported .fpg reader only decodes the space escape.
            % Normalize record delimiters until the reader supports a lossless format.
            value = regexprep(value, '\r\n|[\x00\t\r\n]', ' ');
            if isempty(strtrim(value))
                % Keep the legacy blank placeholder in this whitespace-delimited format.
                value = '""';
            else
                value = strrep(value, ' ', '\_');
            end
        end
    end
end

