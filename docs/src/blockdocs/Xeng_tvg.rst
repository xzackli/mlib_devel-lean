X-Engine TVG
=============
| **Block:** X-Engine TVG (``xeng_tvg``)
| **Block Author**: Jason Manley
| **Document Author**: Jason Manley

+--------------------------------------------------------------------------+
| .. raw:: html                                                            |
|                                                                          |
|    <div id="toctitle">                                                   |
|                                                                          |
| .. rubric:: Contents                                                     |
|    :name: contents                                                       |
|                                                                          |
| .. raw:: html                                                            |
|                                                                          |
|    </div>                                                                |
|                                                                          |
| -  `Summary <#summary>`__                                                |
| -  `Mask Parameters <#mask-parameters>`__                                |
| -  `Ports <#ports>`__                                                    |
| -  `Description <#description>`__                                        |
+--------------------------------------------------------------------------+

Summary 
--------
Basic test vector generator for CASPER X-engines.

Mask Parameters 
----------------

+----------------------------------------+----------------+-----------------------------------------------------+
| Parameter                              | Variable       | Description                                         |
+========================================+================+=====================================================+
| Number of Antennas (2\ :sup:`n`)       | ant\_bits      | Legacy antenna-count exponent.                      |
+----------------------------------------+----------------+-----------------------------------------------------+
| X integration length (2\ :sup:`n`)     | x\_int\_bits   | Exponent of X-engine accumulation length.           |
+----------------------------------------+----------------+-----------------------------------------------------+
| Sync Pulse Period (2\ :sup:`n`)        | sync\_period   | Exponent of valids between sync pulses.             |
+----------------------------------------+----------------+-----------------------------------------------------+

In the m2025a implementation at ``a56efef5``, ``ant_bits`` leaves the
mode 1 ramp at a fixed 16-code cycle with four-bit components and the
mode 3 register index at an eight-row cycle. These periods also apply
at the default ``ant_bits=2``.

Ports 
------

+--------------+-------+--------------------------+-------------------------------------------------------+
| Port         | Dir   | Data Type                | Description                                           |
+==============+=======+==========================+=======================================================+
| tvg\_sel     | in    | ufix\_2\_0               | TVG selection. 0=off (passthrough), 1-3=TVG select.   |
+--------------+-------+--------------------------+-------------------------------------------------------+
| data\_in     | in    | Inherited                | Data input for passthrough.                           |
+--------------+-------+--------------------------+-------------------------------------------------------+
| valid\_in    | in    | Boolean                  | Valid input for passthrough.                          |
+--------------+-------+--------------------------+-------------------------------------------------------+
| sync         | in    | Boolean                  | Sync input for passthrough.                           |
+--------------+-------+--------------------------+-------------------------------------------------------+
| data\_out    | out   | Resolved by the data mux | Selected bypass data or generated pattern.            |
+--------------+-------+--------------------------+-------------------------------------------------------+
| sync\_out    | out   | Boolean                  | Selected bypass or generated sync.                    |
+--------------+-------+--------------------------+-------------------------------------------------------+
| valid\_out   | out   | Boolean                  | Selected bypass or generated valid.                   |
+--------------+-------+--------------------------+-------------------------------------------------------+

The generated table rows are 16 bits wide. The full-precision data mux
resolves its output type from the bypass input and the generated patterns.

Description 
------------
This block generates data in a format suitable for input to a CASPER
X-engine. The ``tvg_sel`` line selects the TVG. If set to zero, it is
configured for passthrough and all input signals are propagated to the
output (TVG is off). Values one through three select a TVG pattern. In
this case, sync pulses are generated internally and valid data is output
all the time. The three patterns are as follows:

#. Inserts a ramp into both polarizations. The intended real code counts
   up from zero, with the imaginary code its four-bit modular negation.
   The m2025a graph at ``a56efef5`` starts the imaginary down-counter at
   15, giving the bitwise complement of the real code.

   +-----------+----------------------+------------------------+
   | Real code | m2025a imaginary     | Intended imaginary     |
   +===========+======================+========================+
   | 0         | 0xF (signed -1)      | 0x0 (signed 0)         |
   +-----------+----------------------+------------------------+
   | 4         | 0xB (signed -5)      | 0xC (signed -4)        |
   +-----------+----------------------+------------------------+

#. Inserts the same constant for all antennas: Pol\ :sub:`1\ real` =
   0.125, Pol\ :sub:`1\ imag` = − 0.75, Pol\ :sub:`2\ real` = 0.5
   and Pol\ :sub:`2\ imag` = − 0.25
#. Cycles through the 16-bit values in input registers ``tv0`` through
   ``tv7``. Each row is held for ``2^x_int_bits`` clocks between resets.
   A sync resets the sequence and can shorten the current row's dwell.
