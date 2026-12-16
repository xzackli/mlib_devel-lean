Partial Delay
==============
| **Block:** Partial Delay Block (``partial_delay``)
| **Library path:** ``casper_library_delays/partial_delay_prog``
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
For a set of parallel inputs which represent consecutive time samples of
the same input signal, this block selects a delay in steps of one
serial sample.

Mask Parameters 
----------------

+------------------+----------------+----------------------------------+
| Parameter        | Variable       | Description                      |
+==================+================+==================================+
| No. of inputs.   | n\_inputs      | The number of parallel inputs.   |
+------------------+----------------+----------------------------------+
| Mux Latency      | mux\_latency   | The latency of each mux block.   |
+------------------+----------------+----------------------------------+

Ports 
------

+-----------------+-------+--------------------+---------------------------------------------------------+
| Port            | Dir   | Data Type          | Description                                             |
+=================+=======+====================+=========================================================+
| delay           | in    | Unsigned Integer   | Selector from 0 through N-1.                            |
+-----------------+-------+--------------------+---------------------------------------------------------+
| In1 … InN       | in    | Inherited          | The N inputs in time order.                             |
+-----------------+-------+--------------------+---------------------------------------------------------+
| Out1 … OutN     | out   | Inherited          | The N delayed outputs in time order.                    |
+-----------------+-------+--------------------+---------------------------------------------------------+

Description
------------

For ``N`` time-ordered lanes and a constant selector ``s``, the absolute
delay is ``N * (mux_latency + 1) - s`` serial samples. Selector zero gives
the baseline delay of ``N * (mux_latency + 1)``. Increasing the selector
advances the output by one sample per step relative to that baseline.
The absolute range is ``N * mux_latency + 1`` through
``N * (mux_latency + 1)`` samples.

With four lanes and ``mux_latency = 0``, selectors 0, 1, 2, and 3 give
delays of 4, 3, 2, and 1 serial samples, respectively.
