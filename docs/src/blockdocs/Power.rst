Power
======
| **Block:** Power (``power``)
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
--------
Computes the power of a complex number.

Mask Parameters 
----------------

+--------------+-----------------+----------------------------------------+
| Parameter    | Variable        | Description                            |
+==============+=================+========================================+
| Bit Width    | BitWidth        | The number of bits in its input.       |
+--------------+-----------------+----------------------------------------+
| Mult Latency | mult\_latency   | Multiplier latency, defaults to 3.     |
+--------------+-----------------+----------------------------------------+
| Add Latency  | add\_latency    | Adder latency, defaults to 2.          |
+--------------+-----------------+----------------------------------------+

Ports 
------

+---------+-------+----------------------------------------+-----------------------------------------------------------------------------------------------------------------+
| Port    | Dir   | Data Type                              | Description                                                                                                     |
+=========+=======+========================================+=================================================================================================================+
| c       | IN    | 2\*BitWidth Fixed point                | A complex number whose higher BitWidth bits are its real part and lower BitWidth bits are its imaginary part.   |
+---------+-------+----------------------------------------+-----------------------------------------------------------------------------------------------------------------+
| power   | OUT   | UFix\_(2\*BitWidth+1)\_(2\*BitWidth)   | The computed power of the input complex number.                                                                 |
+---------+-------+----------------------------------------+-----------------------------------------------------------------------------------------------------------------+

Description 
------------
Usage 
^^^^^^
The power block sums the squares of its real and imaginary input
components. Its latency is the multiplier latency plus the adder latency
(5 clocks by default).