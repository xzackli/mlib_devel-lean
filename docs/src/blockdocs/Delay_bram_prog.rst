Programmable Delay in BRAM
============================
| **Block:** The Programmable Delay in BRAM Block (``delay_bram_prog``)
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
--------
A delay block that uses BRAM for its storage and has a run-time
programmable delay. When delay is changed, some randomly determined
samples will be inserted/dropped from the buffered stream.

Mask Parameters 
----------------

+-------------------------+-----------------+---------------------------------------------------------+
| Parameter               | Variable        | Description                                             |
+=========================+=================+=========================================================+
| Max Delay (2\ :sup:`?`) | MaxDelay        | Address width of the BRAM (2^MaxDelay entries).         |
+-------------------------+-----------------+---------------------------------------------------------+
| BRAM Latency            | bram\_latency   | The latency of the underlying storage BRAM.             |
+-------------------------+-----------------+---------------------------------------------------------+

Ports 
-------

+---------+-------+-------------+-------------------------------------------+
| Port    | Dir   | Data Type   | Description                               |
+=========+=======+=============+===========================================+
| din     | in    |  ???        | The signal to be delayed.                 |
+---------+-------+-------------+-------------------------------------------+
| delay   | in    |  ???        | The run-time programmable delay length.   |
+---------+-------+-------------+-------------------------------------------+
| dout    | out   |  ???        | The delayed signal.                       |
+---------+-------+-------------+-------------------------------------------+

Description 
------------
For a steady delay command, let ``L`` be the BRAM latency in clocks and
``W`` be ``MaxDelay``, the RAM address width. The address counter terminal
is ``(delay - (L + 1)) mod 2^W`` because the subtraction wraps in ``W``
unsigned bits. When ``L + 1`` fits in ``W`` bits, it is the smallest
command that gives the requested delay. Shorter commands give the
requested delay plus a full RAM traversal (``2^W`` clocks) after the
addresses settle. For example, with ``W = 7`` and ``L = 4``,
command 1 gives 129 clocks and command 5 gives 5 clocks.

Changing the command can also insert or drop samples while the addresses
settle. The Single Port wideband delay already adds the required offset
for each bank.
