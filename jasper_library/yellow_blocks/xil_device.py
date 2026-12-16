from .yellow_block import YellowBlock
from verilog import VerilogModule
from .yellow_block_typecodes import *

from math import ceil, floor
from os import environ as env

class xil_device(YellowBlock):
    def initialize(self):
        self.typecode = TYPECODE_BRAM

    def modify_top(self, top):
        # Toolflow shortens self.fullpath before calling modify_top.
        fullpath = self.blk.get('fullpath') or self.fullpath
        dev = top.add_xil_axi4lite_interface(self.unique_name, mode='rw', nbytes=self.memsize, typecode=self.typecode)
        if dev is None:
            previous = next(device for device in top.xil_axi4lite_devices
                            if device.regname == self.unique_name)
            origin = getattr(previous, 'fullpath', '<direct registration>')
            raise ValueError(f'Xilinx AXI device name {self.unique_name!r} is already registered '
                             f'by {origin!r}, conflicting with {fullpath!r}')
        dev.fullpath = fullpath
        dev.base_addr = self.baseaddr
        dev.devtype = getattr(self, 'devtype', None)

    def gen_constraints(self):
        cons=[]
        return cons