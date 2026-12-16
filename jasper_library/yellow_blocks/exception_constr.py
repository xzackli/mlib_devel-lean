import re

from .yellow_block import YellowBlock
from constraints import RawConstraint
from helpers import tcl_word


class _ExceptionConstraint(RawConstraint):
    # Vivado's managed XDC parser does not support Tcl control flow.
    unmanaged = True
    # Castro stores executable Tcl. Bump this when older lookups must be regenerated.
    resolver_version = 2

    def __init__(self, raw, user_module):
        super().__init__(raw)
        self.user_module = user_module


# The original exporter stored its wildcard query in an ordinary RawConstraint.
# Only the multicycle form has a trailing cycle count.
_LEGACY_EXCEPTION = re.compile(
    r'(?:set_false_path|(?P<multi>set_multicycle_path -(?:setup|hold))) -through '
    r'\[get_nets -of_objects \[get_cells (?P<model>[^/\s]+)_inst/(?P=model)_struct/\*\] '
    r'-filter \{NAME =~ \*\S*\*\}\](?(multi) \S+)'
)


def stale_exception_constraint(record):
    """Recognize obsolete SysGen exception records in a Castro manifest."""
    if getattr(record, 'unmanaged', False):
        if getattr(record, 'user_module', None) is not None:
            return getattr(record, 'resolver_version', None) != _ExceptionConstraint.resolver_version
        return 'switch [llength $exception_cells] {' in record.raw
    return _LEGACY_EXCEPTION.fullmatch(record.raw.strip()) is not None


class exception_constr(YellowBlock):
    @property
    def delay_name(self):
        # Match clear_name(fullpath + '_delay') in the MATLAB mask.
        return re.sub(r'[^a-zA-Z0-9]+', '_', self.blk['fullpath'] + '_delay').strip('_')

    def gen_constraints(self, user_modules=None):
        if self.constraint_type == 'False Path Constraint':
            commands = 'set_false_path -through $exception_through'
        elif self.constraint_type == 'Multicycle Constraint':
            cycles = self.num_clock_cycles
            if (type(cycles) not in (int, float) or not 1 <= cycles <= 2**31 - 1
                    or cycles != int(cycles)):
                self.throw_error('Multicycle setup count must be a positive integer within the Tcl int range: %r' % cycles)
            setup = int(cycles)
            commands = (
                'set_multicycle_path -setup -through $exception_through %d\n'
                'set_multicycle_path -hold -through $exception_through %d'
                % (setup, setup - 1)
            )
        else:
            return []

        # Use the original path: Toolflow strips the model from self.fullpath.
        fullpath = self.blk['fullpath']
        delay = self.delay_name
        width = getattr(self, 'delay_width', None)
        if type(width) is not int or width < 1:
            self.throw_error('Missing or invalid Delay output width. Regenerate jasper.per from the model.')
        model = fullpath.split('/', 1)[0]
        module = model + '_ip'
        if user_modules is not None:
            matches = [name for name in (model, module) if name in user_modules]
            if len(matches) != 1:
                self.throw_error('Expected one user module for timing exception %s' % fullpath)
            module = matches[0]
        # Synthesis can inline the SysGen wrapper and model subsystems. Only
        # their generated names, in model order, may precede the named Delay.
        components = [model + '_struct'] + fullpath.split('/')[1:]
        hierarchy = ''.join('(?:%s/)?' % re.sub(r'[^a-zA-Z0-9_]+', '_', part)
                            for part in components)
        if module == model + '_ip':
            # IP Catalog instantiates the SysGen implementation as inst or U0.
            # Only this direct child of the IP can be its retained wrapper.
            hierarchy = '(?:inst/|U0/)?' + hierarchy
        # _instantiate_user_ip places <module>_inst directly under the top.
        # In PR, Vivado scopes this file to the active user_top partition.
        # Match that prefix case-sensitively, even for case-folded VHDL Delay names.
        resolve = rf"""
set exception_root [string trim [current_instance .] /]
if {{$exception_root ne ""}} {{append exception_root /}}
append exception_root {tcl_word(module + '_inst')}
regsub -all {{[][\\.^$*+?(){{}}|]}} $exception_root {{\\&}} exception_root
set exception_scope [format {{NAME =~ "^%s/.*"}} $exception_root]
set exception_path [format {{(?i)^%s/{hierarchy}{delay}}} $exception_root]
set exception_filter [format {{%s && NAME =~ "%s$"}} $exception_scope $exception_path]
set exception_cells [get_cells -quiet -hierarchical -regexp -filter $exception_filter]
set exception_filter [format {{%s && NAME =~ "%s_q(_net)?(\[[0-9]+\])?$"}} $exception_scope $exception_path]
set exception_nets [get_nets -quiet -hierarchical -regexp -filter $exception_filter]
if {{[llength $exception_cells] > 1}} {{
    error {{Timing exception for {delay}: multiple matching Delay cells}}
}}
set exception_through $exception_nets
set exception_buses {{}}
if {{[llength $exception_nets]}} {{lappend exception_buses $exception_nets}}
if {{[llength $exception_cells] == 1}} {{
    # Synthesis may rename both q and its net. On the exact Delay cell,
    # validate all output pins as one complete signal of the exported width.
    set exception_through [get_pins -quiet -of_objects $exception_cells -filter {{DIRECTION == OUT}}]
    if {{[llength $exception_nets]}} {{
        if {{[llength $exception_through] != [llength $exception_nets] ||
            [lsort [get_property -quiet NAME [get_nets -quiet -of_objects $exception_through]]] ne
            [lsort [get_property -quiet NAME $exception_nets]]}} {{
            error {{Timing exception for {delay}: Delay pins and nets disagree}}
        }}
    }}
    lappend exception_buses $exception_through
}}
# Require the model's complete output, including the high-order bus bits.
if {{![llength $exception_through]}} {{
    error {{Timing exception for {delay}: missing Delay output}}
}}
foreach bus $exception_buses {{
    set exception_count [llength $bus]
    set exception_stems {{}}
    set exception_bits {{}}
    foreach endpoint [get_property -quiet NAME $bus] {{
        if {{[regexp {{^(.*)\[([0-9]+)\]$}} $endpoint -> stem bit]}} {{
            lappend exception_stems $stem
            lappend exception_bits $bit
        }}
    }}
    set exception_bit_count [llength $exception_bits]
    set exception_unique_bits [lsort -integer -unique $exception_bits]
    if {{$exception_count != {width} ||
         ({width} > 1 && $exception_bit_count != {width}) ||
         ($exception_bit_count > 0 &&
          ([llength [lsort -unique $exception_stems]] != 1 ||
           [llength $exception_unique_bits] != $exception_count ||
           [lindex $exception_unique_bits 0] != 0 ||
           [lindex $exception_unique_bits end] != {width} - 1))}} {{
        error {{Timing exception for {delay}: ambiguous or incomplete Delay output}}
    }}
}}
"""
        return [_ExceptionConstraint(resolve.lstrip() + commands, module)]
