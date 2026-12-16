import re
import subprocess
from functools import lru_cache
from pathlib import Path
from tempfile import TemporaryDirectory

from .yellow_block import YellowBlock
from constraints import PortConstraint, MaxDelayConstraint, MinDelayConstraint, FalsePathConstraint, RawConstraint
from helpers import to_int_list


@lru_cache(maxsize=None)
def _e3_delay_pins(part):
    """Find bonded SelectIO pins in the part's HP and HR banks (exclude HDIO)."""
    script = """
create_project -part [lindex $argv 0] gpio_pins ./gpio_pins
set_property DESIGN_MODE PinPlanning [current_fileset]
open_io_design -name io_1
set banks [get_iobanks -filter {BANK_TYPE =~ *HIGH_PERFORMANCE || BANK_TYPE =~ *HIGH_RANGE}]
set fp [open pins.txt w]
foreach bank $banks {
    foreach pin [get_package_pins -quiet -filter "IS_GENERAL_PURPOSE && BANK == $bank"] {
        puts $fp [get_property NAME $pin]
    }
}
close $fp
"""
    with TemporaryDirectory() as directory:
        query = Path(directory) / 'query.tcl'
        query.write_text(script)
        try:
            subprocess.run(['vivado', '-mode', 'batch', '-nojournal', '-nolog',
                            '-source', str(query), '-tclargs', part],
                           cwd=directory, check=True)
            return frozenset((query.parent / 'pins.txt').read_text().split())
        except (OSError, subprocess.CalledProcessError) as error:
            raise ValueError('Cannot query the Vivado I/O bank database for %s' % part) from error


def _gpio_architecture(platform):
    """Translate platform family metadata, or the part number on older boards."""
    part = platform.fpga.lower()
    family = platform.conf.get('family', '')
    if family:
        key = re.sub(r'[\s_-]', '', str(family).lower()).replace('+', 'plus').replace('ultrascale', 'u')
        if key in ('7series', 'series7', 'artix7', 'kintex7', 'virtex7', 'spartan7', 'zynq', 'zynq7000'):
            return '7SERIES'
        if key in ('u', 'kintexu', 'virtexu'):
            return 'ULTRASCALE'
        if key in ('uplus', 'artixuplus', 'kintexuplus', 'virtexuplus', 'virtexuplus58g',
                   'virtexuplushbm', 'zynquplus', 'zynquplusmpsoc', 'zynquplusrfsoc', 'rfsoc'):
            return 'ULTRASCALE_PLUS'
    else:
        # Kintex/Virtex numbers without a P suffix identify original UltraScale.
        if re.match(r'^x[caq][kv]u\d+-', part):
            return 'ULTRASCALE'
        if re.match(r'^x[caq](?:[akv]u\d+p|zu\d+[a-z]+|u\d+[a-z]*|k(?:24|26))-', part):
            return 'ULTRASCALE_PLUS'
        if re.match(r'^x[caq]7(?:[aksz]|v[xh]?)\d', part):
            return '7SERIES'
    raise ValueError('Unknown GPIO architecture for part %s (family %r). Set the platform '
                     'YAML family to 7series, ultrascale, or ultrascaleplus.' % (part, family))


class gpio(YellowBlock):
    def initialize(self):
        if not hasattr(self, 'use_iodelay'):
            self.use_iodelay = False

        if self.arith_type == 'Boolean':
            # The yellow block will set a value for bitwidth,
            # override it here if the data type is boolean.
            self.bitwidth = 1
        else:
            width = int(self.bitwidth)
            if self.use_ddr and not isinstance(self.bitwidth, str) and self.bitwidth != width:
                raise ValueError('DDR GPIO requires a positive even bitwidth')
            self.bitwidth = width

        # If we're DDRing, we only need half the number of pins...
        if self.use_ddr:
            if self.bitwidth <= 0 or self.bitwidth % 2:
                raise ValueError('DDR GPIO requires a positive even bitwidth')
            self.pad_bitwidth = self.bitwidth // 2
        else:
            self.pad_bitwidth = self.bitwidth
        # hack for new gpio parameters that don't include platform name
        self.io_group = self.io_group_real
        # provide an override if the user is using a custom IO bank name
        if self.io_group == 'custom':
            self.io_group = self.io_group_custom
        self.use_diffio = ((self.io_group in ['zdok0','zdok1','mdr','qsh','sync_in','sync_out', 'aux_clk_diff']) and not self.use_single_ended)
        self.managed_led = (self.platform.conf.get('manage_leds') == True
                            and self.io_group == self.platform.conf.get('managed_led_bank', 'led')
                            and self.io_dir == 'out' and not self.use_diffio and not self.use_ddr)

        physical = self.io_group != 'gateway' and not self.managed_led
        ddr_output = self.use_ddr and self.io_dir == 'out'
        if physical and (self.use_iodelay or ddr_output):
            self.architecture = _gpio_architecture(self.platform)
            if ddr_output and self.architecture != '7SERIES' and self.reg_iob:
                raise ValueError('GPIO %s on %s: UltraScale DDR output cannot sample opposite edges '
                                 'with Register at IOB enabled. Use SDR or select fabric '
                                 'registers on a custom GPIO bank.' % (self.fullpath, self.platform.fpga))
            if self.use_iodelay:
                self._check_delay_support(self.platform.fpga.lower())

        # Set the module we need to instantiate
        if self.use_diffio:
            if self.io_dir == 'in':
                self.module = 'diffgpio_ext2simulink'
            elif self.io_dir == 'out':
                self.module = 'diffgpio_simulink2ext'
        else:
            if self.io_dir == 'in':
                self.module = 'gpio_ext2simulink'
            elif self.io_dir == 'out':
                self.module = 'gpio_simulink2ext'
        # add the source files, which have the same name as the module
        self.add_source(self.module)

        # Create a name for the external pins, which depends on the type of yellow block,
        # but not the model name (i.e., NOT self.fullname). This makes PR easier since
        # the top-level interface doesn't vary between models.
        pins = to_int_list(self.bit_index)
        start_pin = pins[0]
        end_pin = pins[-1]
        self.portbase = "{blocktype}_{iotype}_{start}_{end}".format(
            blocktype=self.blocktype, iotype=self.io_group, start=start_pin, end=end_pin)

    def _check_delay_support(self, part):
        if self.architecture == '7SERIES':
            raise ValueError('GPIO %s on %s requires UltraScale E3 delay resources'
                             % (self.fullpath, part))
        # Original Kintex/Virtex UltraScale SelectIO banks are all HP or HR.
        # UltraScale+ also has HD banks, which have no programmable delays.
        if self.architecture == 'ULTRASCALE':
            return
        capable = _e3_delay_pins(part)
        groups = (self.io_group + '_p', self.io_group + '_n') if self.use_diffio else (self.io_group,)
        indices = to_int_list(self.bit_index)
        for group in groups:
            for pin in self.platform.get_pins(group, indices):
                if pin.loc not in capable:
                    raise ValueError('GPIO %s pin %s (%s on %s) has no E3 delay resource'
                                     % (self.fullpath, pin.loc, group, part))

    def gen_children(self):
        if self.use_iodelay:
            self.ctrl_reg = YellowBlock.make_block({
                          'tag': 'xps:sw_reg',
                          'io_dir': 'From Processor',
                          'name': self.fullname + '_delay_ctrl',
                          'fullpath': self.fullpath + '_delay_ctrl',
                       }, self.platform)
            return [self.ctrl_reg]
        else:
            return []

    def modify_top(self,top):
        gateway_name = self.gateway_name('gateway', clean_stem=True)

        # A gateway-only port exposes the full fabric bus to the top-level
        # template, which is responsible for any physical I/O and DDR.
        if self.io_group == 'gateway':
            top.add_port(self.name, dir=self.io_dir, width=self.bitwidth)
            top.add_signal(gateway_name, width=self.bitwidth)
            if self.io_dir == 'in':
                top.assign_signal(gateway_name, self.name)
            else:
                top.assign_signal(self.name, gateway_name)
            return

        inst = top.get_instance(entity=self.module, name=self.fullname)
        inst.add_parameter('CLK_PHASE', self.reg_clk_phase)
        inst.add_port('clk', signal='user_clk', parent_sig=False)
        inst.add_port('clk90', signal='user_clk90', parent_sig=False)
        inst.add_port('gateway', signal=gateway_name, width=self.bitwidth)
        if self.use_iodelay:
            inst.add_port('delay_load_en', signal="%s_user_data_out[24]"%self.ctrl_reg.fullname, parent_sig=False)
            inst.add_port('delay_rst', signal="%s_user_data_out[16]"%self.ctrl_reg.fullname, parent_sig=False)
            inst.add_port('delay_val', signal="%s_user_data_out[8:0]"%self.ctrl_reg.fullname, width=9, parent_sig=False)
            inst.add_parameter('USE_DELAY', 1)
            if not self.managed_led:
                inst.add_parameter('SIM_DEVICE', '"%s"' % self.architecture)
        else:
            inst.add_parameter('USE_DELAY', 0)
        inst.add_parameter('WIDTH', str(self.bitwidth))
        inst.add_parameter('DDR', '1' if self.use_ddr  else '0')
        if self.use_ddr and self.io_dir == 'out' and self.architecture != '7SERIES':
            inst.add_parameter('ULTRASCALE', 1)
        inst.add_parameter('REG_IOB', '"true"' if self.reg_iob else '"false"')
        
        # The board support package routes managed LEDs through its own logic.
        if self.managed_led:
            leds = ['dsp_leds_i[%d]' % pin for pin in to_int_list(self.bit_index)]
            led_name = '{' + ','.join(reversed(leds)) + '}' if self.bitwidth > 1 else leds[0]
            inst.add_port('io_pad', signal=led_name, width=self.pad_bitwidth, parent_sig=False, parent_port=False)
            inst.add_parameter('PORT_BYPASS', '1')
        else:
            # Just dealing with normal GPIOs
            external_port_name = self.portbase + '_ext'
            
            if self.use_diffio:
                inst.add_port('io_pad_p', signal=external_port_name + '_p', dir=self.io_dir, width=self.pad_bitwidth, parent_port=True)
                inst.add_port('io_pad_n', signal=external_port_name + '_n', dir=self.io_dir, width=self.pad_bitwidth, parent_port=True)
            else:
                inst.add_port('io_pad', signal=external_port_name, dir=self.io_dir, width=self.pad_bitwidth, parent_port=True)
        
    def gen_constraints(self):
        if self.io_group == 'gateway' or self.managed_led:
            return []
        if self.use_diffio:
            const = []
            const += [PortConstraint(self.portbase+'_ext_p', self.io_group + '_p', port_index=list(range(self.pad_bitwidth)), iogroup_index=to_int_list(self.bit_index))]
            const += [PortConstraint(self.portbase+'_ext_n', self.io_group + '_n', port_index=list(range(self.pad_bitwidth)), iogroup_index=to_int_list(self.bit_index))]
            #Constrain the I/O (it is assumed that this I/O is not timing critical and set_false_path is used)
            #NB: The set_max_delay and set_min_delay is important as Vivado will report that these signals are not
            #constrained without it
            if self.io_dir == 'in':
                const += [MaxDelayConstraint(sourcepath='[get_ports {%s_ext_p[*]}]' % self.portbase, constdelay_ns=1.0)]
                const += [MaxDelayConstraint(sourcepath='[get_ports {%s_ext_n[*]}]' % self.portbase, constdelay_ns=1.0)]
                const += [MinDelayConstraint(sourcepath='[get_ports {%s_ext_p[*]}]' % self.portbase, constdelay_ns=1.0)]
                const += [MinDelayConstraint(sourcepath='[get_ports {%s_ext_n[*]}]' % self.portbase, constdelay_ns=1.0)]
                const += [FalsePathConstraint(sourcepath='[get_ports {%s_ext_p[*]}]' % self.portbase)]
                const += [FalsePathConstraint(sourcepath='[get_ports {%s_ext_n[*]}]' % self.portbase)]

            elif self.io_dir == 'out':
                const += [MaxDelayConstraint(destpath='[get_ports {%s_ext_p[*]}]' % self.portbase, constdelay_ns=1.0)]
                const += [MaxDelayConstraint(destpath='[get_ports {%s_ext_n[*]}]' % self.portbase, constdelay_ns=1.0)]
                const += [MinDelayConstraint(destpath='[get_ports {%s_ext_p[*]}]' % self.portbase, constdelay_ns=1.0)]
                const += [MinDelayConstraint(destpath='[get_ports {%s_ext_n[*]}]' % self.portbase, constdelay_ns=1.0)]
                const += [FalsePathConstraint(destpath='[get_ports {%s_ext_p[*]}]' % self.portbase)]
                const += [FalsePathConstraint(destpath='[get_ports {%s_ext_n[*]}]' % self.portbase)]
            return const
        else:
            const = []

            external_port_name = self.portbase + '_ext'
            const += [PortConstraint(external_port_name, self.io_group, port_index=list(range(self.pad_bitwidth)), iogroup_index=to_int_list(self.bit_index))]
            
            #Constrain the I/O (it is assumed that this I/O is not timing critical and set_false_path is used)
            #NB: The set_max_delay and set_min_delay is important as Vivado will report that these signals are not
            #constrained without it
            if self.io_dir == 'in':
                const += [MaxDelayConstraint(sourcepath='[get_ports {%s_ext[*]}]' % self.portbase, constdelay_ns=1.0)]
                const += [MinDelayConstraint(sourcepath='[get_ports {%s_ext[*]}]' % self.portbase, constdelay_ns=1.0)]
                const += [FalsePathConstraint(sourcepath='[get_ports {%s_ext[*]}]' % self.portbase)]
                termination = self.termination.upper() if self.termination is not None else 'NONE'
                if termination != 'NONE':
                    if self.pad_bitwidth == 1:
                        # Accept either spelling of the one-bit port after synthesis.
                        ports = '[get_ports -quiet {%s %s[0]}]' % (external_port_name, external_port_name)
                    else:
                        ports = '[get_ports {%s[*]}]' % external_port_name
                    const += [RawConstraint('set_property PULLTYPE %s %s' % (termination, ports))]
            elif self.io_dir == 'out':
                const += [MaxDelayConstraint(destpath='[get_ports {%s_ext[*]}]' % self.portbase, constdelay_ns=1.0)]
                const += [MinDelayConstraint(destpath='[get_ports {%s_ext[*]}]' % self.portbase, constdelay_ns=1.0)]
                const += [FalsePathConstraint(destpath='[get_ports {%s_ext[*]}]' % self.portbase)]
            return const


