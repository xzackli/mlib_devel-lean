Programmable Wideband Delay
============================
| **Block:** Programmable Wideband Delay (``delay_wideband_prog``)
| **Block Author**: Jason Manley, Mekhala Muley
| **Document Author**: Jason Manley, Mekhala Muley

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
---------
A BRAM-based delay block with a run-time programmable delay for parallel
inputs representing consecutive samples.

Mask Parameters 
-----------------

+-------------------------------------+-------------------+---------------------------------------------------------------------------------------+
| Parameter                           | Variable          | Description                                                                           |
+=====================================+===================+=======================================================================================+
| Max Delay                           | max\_delay        | Requested capacity in serial sample clocks.                                           |
+-------------------------------------+-------------------+---------------------------------------------------------------------------------------+
| Number of simultaneous inputs (2^?) | n\_inputs\_bits   | Base-two logarithm of the number of lanes.                                            |
+-------------------------------------+-------------------+---------------------------------------------------------------------------------------+
| BRAM Latency                        | bram\_latency     | BRAM latency in clocks. Minimum 1, default 2.                                         |
+-------------------------------------+-------------------+---------------------------------------------------------------------------------------+
| Select type of BRAM                 | bram\_type        | Single Port or Dual Port (default).                                                   |
+-------------------------------------+-------------------+---------------------------------------------------------------------------------------+
| Asynchronous operation              | async             | Adds en and dvalid. Available with Dual Port only.                                    |
+-------------------------------------+-------------------+---------------------------------------------------------------------------------------+

Ports 
-------

+----------------------+-------+--------------------+---------------------------------------------------------------------+
| Port                 | Dir   | Data Type          | Description                                                         |
+======================+=======+====================+=====================================================================+
| sync                 | in    | Boolean            | Synchronization pulse.                                              |
+----------------------+-------+--------------------+---------------------------------------------------------------------+
| delay                | in    | Unsigned Integer   | Requested delay in serial sample clocks.                            |
+----------------------+-------+--------------------+---------------------------------------------------------------------+
| ld\_delay            | in    | Boolean            | Capture delay on the clock edge when asserted.                      |
+----------------------+-------+--------------------+---------------------------------------------------------------------+
| data\_in0 … N-1      | in    | Inherited          | The N input lanes to delay.                                         |
+----------------------+-------+--------------------+---------------------------------------------------------------------+
| en                   | in    | Boolean            | Enables bank address advancement in asynchronous mode.              |
+----------------------+-------+--------------------+---------------------------------------------------------------------+
| sync\_out            | out   | Boolean            | Delayed synchronization pulse.                                      |
+----------------------+-------+--------------------+---------------------------------------------------------------------+
| data\_out0 … N-1     | out   | Inherited          | The N delayed output lanes.                                         |
+----------------------+-------+--------------------+---------------------------------------------------------------------+
| dvalid               | out   | Boolean            | Delayed enable indicating valid output in asynchronous mode.        |
+----------------------+-------+--------------------+---------------------------------------------------------------------+

Description
-------------

With ``ld_delay`` low, the block holds the last captured delay command.
The requested capacity is rounded up to a power of two per bank after
dividing by the lane count. Dual Port requires a capacity greater than
one frame. Single Port requires a rounded capacity of at least two
entries more than the BRAM latency in each bank.

The block has a fixed baseline delay in addition to the requested
delay. Single Port adds an internal address offset and clips commands
to ``(2^ram_bits - bram_latency - 1) * N - 1``. Dual Port keeps
``2^ram_bits`` depth per bank and clips commands to
``(2^ram_bits - 2) * N`` so fine-rotation carries never wrap or collide
with the active write address. Changing a Single Port delay can disturb
the buffered output while the addresses settle.
