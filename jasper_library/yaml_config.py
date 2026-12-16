"""YAML loading for the platform and peripheral build configurations."""

from copy import copy
import re

import yaml


_STRING_TAG = 'tag:yaml.org,2002:str'
_INTEGER_TAGS = ('tag:yaml.org,2002:int', 'tag:yaml.org,2002:python/int',
                 'tag:yaml.org,2002:python/long')
_FLOAT_TAGS = ('tag:yaml.org,2002:float', 'tag:yaml.org,2002:python/float')
_DIGITS = r'\d(?:_?\d)*'
DECIMAL_WIDTH = re.compile(
    rf'[+-]?(?:{_DIGITS}(?:\.(?:{_DIGITS})?)?|\.{_DIGITS})(?:[eE][+-]?{_DIGITS})?'
)
_YAML_INTEGER = re.compile(r'''
    [+-]?(?:
        0b(?:_?[01])+ |
        0x(?:_?[0-9a-fA-F])+ |
        0[oO](?:_?[0-7])+ |
        0(?:_?[0-7])* |
        [1-9](?:_?[0-9])*(?::(?:[0-5]_?)?[0-9])*
    )
''', re.VERBOSE)
_INTEGRAL_SEXAGESIMAL = re.compile(
    r'[+-]?[0-9](?:_?[0-9])*(?::[0-5]?[0-9])+\.(?:0(?:_?0)*)?'
)


class _WidthLoader(yaml.Loader):
    def _width_scalar(self, node):
        if node.tag not in _INTEGER_TAGS + _FLOAT_TAGS:
            return node
        # PyYAML also reads a scalar from a tagged mapping's '=' entry.
        text = self.construct_scalar(node)
        if node.tag in _INTEGER_TAGS:
            if _YAML_INTEGER.fullmatch(text.strip()):
                return node
        elif _INTEGRAL_SEXAGESIMAL.fullmatch(text.strip()):
            return node
        elif DECIMAL_WIDTH.fullmatch(text.strip()):
            # Keep decimal precision until the block checks the fixed interface.
            return yaml.ScalarNode(_STRING_TAG, text)
        # Preserve the tag for the diagnostic. For example, !!float 0x200
        # would otherwise look like valid hexadecimal mask text.
        tag = node.tag.rsplit(':', 1)[-1]
        return yaml.ScalarNode(_STRING_TAG, f'!!{tag} {text}')

    def _map_field(self, node, name, transform):
        """Copy a changed mapping so aliases and merge sources keep their values."""
        if not isinstance(node, yaml.MappingNode):
            return node
        self.flatten_mapping(node)
        entries = node.value.copy()
        for index in reversed(range(len(entries))):
            key, value = entries[index]
            if name is None or self.construct_object(key) == name:
                entries[index] = (key, transform(value))
                if name is not None:
                    break  # An explicit field overrides its merged defaults.
        if entries != node.value:
            node = copy(node)
            node.value = entries
        return node


class PlatformLoader(_WidthLoader):
    def construct_document(self, node):
        def ddr4(config):
            return self._map_field(config, 'bitwidth', self._width_scalar)

        return super().construct_document(self._map_field(node, 'ddr4', ddr4))


class PeripheralLoader(_WidthLoader):
    def _block(self, node):
        if isinstance(node, yaml.MappingNode):
            self.flatten_mapping(node)
            # Later entries override earlier entries, including merged defaults.
            fields = {self.construct_object(key): value for key, value in node.value}
            tag = fields.get('tag')
            if tag is not None and self.construct_object(tag) == 'xps:ddr4':
                return self._map_field(node, 'width', self._width_scalar)
        return node

    def construct_document(self, node):
        def yellow_blocks(blocks):
            return self._map_field(blocks, None, self._block)

        return super().construct_document(self._map_field(node, 'yellow_blocks', yellow_blocks))
