Pulse Extender
===============
| **Block:** Pulse Extender Block (``pulse_ext``)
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
Extends a boolean signal to be high for the specified number of clocks
after the last high input.

Mask Parameters 
----------------

+-------------------+--------------+-------------------------------------------------------------------------------------------+
| Parameter         | Variable     | Description                                                                               |
+===================+==============+===========================================================================================+
| Length of Pulse   | pulse\_len   | Specifies number of clocks after the last high input for which the output is held high.   |
+-------------------+--------------+-------------------------------------------------------------------------------------------+

Ports 
------

+--------+-------+-------------+----------------------------------+
| Port   | Dir   | Data Type   | Description                      |
+========+=======+=============+==================================+
| in     | in    | Boolean     | Input boolean signal.            |
+--------+-------+-------------+----------------------------------+
| out    | out   | Boolean     | Pulse-extended boolean signal.   |
+--------+-------+-------------+----------------------------------+

Description 
------------
Extends a boolean signal to be high for the specified number of clocks
after the last high input. If a new in pulse (input high) occurs, the
counter determining the output pulse length is reset.

Embedded accumulator copies
~~~~~~~~~~~~~~~~~~~~~~~~~~~
The ``pulse_ext`` subsystems inside ``addr_bram_vacc``,
``simple_bram_vacc``, and ``dsp48e_bram_vacc`` start their timed
output on a rising edge. For example, with ``pulse_len=4`` and an input
held high for ten clocks, the output pulse expires while the input is
still high. A new rising edge restarts the timing window, including
when it arrives during an active output pulse.
