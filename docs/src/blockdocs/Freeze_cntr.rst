Freeze Counter Block
=====================
| **Block:** Freeze Counter Block (``freeze_cntr``)
| **Block Author**: Aaron Parsons
| **Document Author**: Aaron Parsons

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
A freeze counter accepts one write per address and asserts ``done`` after
the last write.

Mask Parameters 
----------------

+------------------------------+---------------+--------------------------------------------------------------------------------------+
| Parameter                    | Variable      | Description                                                                          |
+==============================+===============+======================================================================================+
| Counter Length (2\ :sup:`?`) | CounterBits   | Number of address bits. The last write uses address ``2^CounterBits - 1``.           |
+------------------------------+---------------+--------------------------------------------------------------------------------------+

Ports 
-------

+--------+-------+-------------+-----------------------------------------------------------------------------------+
| Port   | Dir   | Data Type   | Description                                                                       |
+========+=======+=============+===================================================================================+
| en     | in    |  ???        | Advance the counter on each accepted write.                                       |
+--------+-------+-------------+-----------------------------------------------------------------------------------+
| rst    | in    |  ???        | Reset counter to 0.                                                               |
+--------+-------+-------------+-----------------------------------------------------------------------------------+
| addr   | out   |  ???        | Current write address. Holds zero while ``done`` is asserted.                     |
+--------+-------+-------------+-----------------------------------------------------------------------------------+
| we     | out   | Boolean     | Asserted when ``en`` is high and both ``rst`` and ``done`` are low.               |
+--------+-------+-------------+-----------------------------------------------------------------------------------+
| done   | out   | Boolean     | Asserted after the last accepted write and held until reset.                      |
+--------+-------+-------------+-----------------------------------------------------------------------------------+

Description 
-------------
With ``CounterBits = 5``, 32 accepted writes use addresses 0 through 31.
After the write at address 31, ``addr`` wraps to 0, ``we`` is deasserted
and ``done`` is asserted. The outputs hold these values until reset.
This block is useful for writing data in a single pass to memory without
looping.