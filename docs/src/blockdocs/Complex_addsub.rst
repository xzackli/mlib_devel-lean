Complex Adder/Subtractor
=========================
| **Block:** Complex Adder/Subtractor (``complex_addsub``)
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
The block combines the components of two complex inputs, ``a`` and ``b``,
and halves each result. The two packed output ports are labeled ``a+b``
and ``a-b``.

Mask Parameters 
-----------------

+---------------+----------------+------------------------------------------+
| Parameter     | Variable       | Description                              |
+===============+================+==========================================+
| Bit Width     | BitWidth       | The number of bits in its input.         |
+---------------+----------------+------------------------------------------+
| Add Latency   | add\_latency   | The latency of the adders/subtractors.   |
+---------------+----------------+------------------------------------------+

Ports 
------

+--------+-------+---------------------------+--------------------------------------------------------------------------------------------------------------------------+
| Port   | Dir   | Data Type                 | Description                                                                                                              |
+========+=======+===========================+==========================================================================================================================+
| a      | IN    | 2\*BitWidth Fixed point   | The first complex number whose higher BitWidth bits are its real part and lower BitWidth bits are its imaginary part.    |
+--------+-------+---------------------------+--------------------------------------------------------------------------------------------------------------------------+
| b      | IN    | 2\*BitWidth Fixed point   | The second complex number whose higher BitWidth bits are its real part and lower BitWidth bits are its imaginary part.   |
+--------+-------+---------------------------+--------------------------------------------------------------------------------------------------------------------------+
| a+b    | OUT   | 2\*BitWidth Fixed point   | Upper bits are ``(real(a) + real(b)) / 2``. Lower bits are ``(imag(a) - imag(b)) / 2``.                                  |
+--------+-------+---------------------------+--------------------------------------------------------------------------------------------------------------------------+
| a-b    | OUT   | 2\*BitWidth Fixed point   | Upper bits are ``(imag(a) + imag(b)) / 2``. Lower bits are ``(real(b) - real(a)) / 2``.                                  |
+--------+-------+---------------------------+--------------------------------------------------------------------------------------------------------------------------+

Description 
-------------
Usage 
^^^^^^
The top output, ``a+b``, packs half the sum of the real parts in the upper
BitWidth bits and half the difference of the imaginary parts in the lower
BitWidth bits. The bottom output, ``a-b``, packs half the sum of the
imaginary parts in the upper BitWidth bits and half of ``real(b) - real(a)``
in the lower BitWidth bits. Each component is rounded to nearest with ties
to even, then wrapped to BitWidth bits. The latency is twice ``add_latency``.