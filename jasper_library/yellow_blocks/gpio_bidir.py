from .yellow_block import YellowBlock
from constraints import PortConstraint
from helpers import to_int_list
import logging

class gpio_bidir(YellowBlock):
    def initialize(self):
        width = int(self.bitwidth)
        if width <= 0 or (not isinstance(self.bitwidth, str) and self.bitwidth != width):
            raise ValueError('Bidirectional GPIO requires a positive integer bitwidth')
        self.bitwidth = width
        self.pin_indices = to_int_list(self.bit_index)
        if len(self.pin_indices) != self.bitwidth:
            raise ValueError('Bidirectional GPIO bitwidth %d requires %d pin indices; got %d'
                             % (self.bitwidth, self.bitwidth, len(self.pin_indices)))
        # add the source files, which have the same name as the module
        self.module = 'gpio_bidir'
        self.add_source(self.module)

    def modify_top(self,top):
        external_port_name = self.fullname + '_ext'

        inst = top.get_instance(entity=self.module, name=self.fullname)
        inst.add_port('clk', signal='user_clk', parent_sig=False)
        inst.add_port('dio_buf', signal=external_port_name, dir='inout', width=self.bitwidth, parent_port=True)
        inst.add_port('din_i', signal=self.gateway_name('din_i'), width=self.bitwidth)
        inst.add_port('dout_o', signal=self.gateway_name('dout_o'), width=self.bitwidth)
        inst.add_port('in_not_out_i', signal=self.gateway_name('in_not_out_i'))
        inst.add_parameter('WIDTH', str(self.bitwidth))

    def gen_constraints(self):
        return [PortConstraint(self.fullname+'_ext', self.io_group, port_index=list(range(self.bitwidth)), iogroup_index=self.pin_indices)]