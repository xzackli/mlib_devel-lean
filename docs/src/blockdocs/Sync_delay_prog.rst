Programmable Sync Delay
========================
| **Block:** Programmable Sync Delay (``sync_delay_prog``)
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
Delay an infrequent boolean pulse by a programmable number of clock
cycles. Each ``sync`` pulse samples ``delay`` and replaces any countdown
whose output is still pending.

Mask Parameters 
----------------

+---------------------------+------------+------------------------------------+
| Parameter                 | Variable   | Description                        |
+===========================+============+====================================+
| Max Delay (2\ :sup:`?`)   | MaxDelay   | Counter width in bits. Max delay   |
|                           |            | is ``2^MaxDelay - 1`` clocks.      |
+---------------------------+------------+------------------------------------+

Ports 
------

+-------------+-------+-------------+-------------------------------------------+
| Port        | Dir   | Data Type   | Description                               |
+=============+=======+=============+===========================================+
| sync        | in    |  ???        | Samples delay and starts the countdown.   |
+-------------+-------+-------------+-------------------------------------------+
| delay       | in    |  ???        | Delay in clocks, sampled on sync.         |
+-------------+-------+-------------+-------------------------------------------+
| sync\_out   | out   |  ???        | The delayed boolean signal.               |
+-------------+-------+-------------+-------------------------------------------+

Description 
------------
The counter advances on each clock during a countdown. The block samples
``delay`` only when ``sync`` is asserted. A new ``sync`` replaces any pending
countdown. A pulse already due on that clock still appears at ``sync_out``.
In the saved library block, a delay of zero produces no new output pulse.