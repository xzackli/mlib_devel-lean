from glob import glob
import os

from .yellow_block import YellowBlock

class dcp(YellowBlock):
    def initialize(self):
        configured = getattr(self, 'dcp_file', None)
        if not isinstance(configured, str) or not configured.strip():
            self.throw_error('No design checkpoint matches %r' % configured)
        target = os.path.join(self.hdl_root, configured)
        candidates = [target] if os.path.exists(target) else glob(target)
        matches = [filename for filename in candidates
                   if filename.lower().endswith('.dcp') and os.path.isfile(filename)]
        if not matches:
            self.throw_error('No design checkpoint matches %r' % configured)
        self.sources.extend(matches)
