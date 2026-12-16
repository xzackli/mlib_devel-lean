DDS
====
| **Block:** DDS (``dds``)
| **Block Author**: Aaron Parsons
| **Document Author**: Ben Blackman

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
|                                                                          |
|    -  `Usage <#usage>`__                                                 |
+--------------------------------------------------------------------------+

Summary 
---------
Generates sines and cosines of different phases and outputs them in
parallel.

Mask Parameters 
-----------------

+---------------------------------+--------------+-----------------------------------------+
| Parameter                       | Variable     | Description                             |
+=================================+==============+=========================================+
| Frequency Divisions (M)         | freq\_div    | Denominator of the frequency.           |
+---------------------------------+--------------+-----------------------------------------+
| Frequency (? /M \* $2$ \* pi)   | freq         | Numerator of the frequency.             |
+---------------------------------+--------------+-----------------------------------------+
| Parallel LOs                    | num\_lo      | Number of parallel local oscillators.   |
+---------------------------------+--------------+-----------------------------------------+
| Bit Width                       | n\_bits      | Bit width of the outputs.               |
+---------------------------------+--------------+-----------------------------------------+
| Latency                         | csp\_latency | Lookup latency for oscillating outputs. |
+---------------------------------+--------------+-----------------------------------------+

Ports 
-------

+--------+-------+-------------------------------+------------------------------------------------------------+
| Port   | Dir   | Data Type                     | Description                                                |
+========+=======+===============================+============================================================+
| sinX   | OUT   | Fix\_(n\_bits)\_(n\_bits-1)   | Negative sine output of the Xth local oscillator.          |
+--------+-------+-------------------------------+------------------------------------------------------------+
| cosX   | OUT   | Fix\_(n\_bits)\_(n\_bits-1)   | Cosine output corresponding to the Xth local oscillator.   |
+--------+-------+-------------------------------+------------------------------------------------------------+

Description 
-------------

Usage 
^^^^^^^
Each of the ``num_lo`` lanes outputs negative sine and cosine. The lane
phases advance by ``mod(num_lo*freq, freq_div)`` table entries per clock.
When this step is zero, every lane outputs a constant with zero latency.
For a nonzero step, the outputs oscillate with a lookup latency of
``csp_latency`` clocks.
