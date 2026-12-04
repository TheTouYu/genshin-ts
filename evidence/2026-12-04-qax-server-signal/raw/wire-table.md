# wire 核对（tools/decode-gia.ts 输出摘要）

GIA: evidence/2026-12-04-qax-server-signal/raw/graph.gia (4208 B)
root.graph.name = _GSTS_qax_server_signal ; root.graph.id = {"class":10000,"type":20000,"kind":21001,"id":1073741825}
root.graph.relatedIds = [{"class":23,"type":0,"id":1610612744},{"class":23,"type":0,"id":1610612745},{"class":23,"type":0,"id":1610612738},{"class":23,"type":0,"id":1610612741},{"class":23,"type":0,"id":1610612742},{"class":23,"type":0,"id":1610612737}]
accessories = 6 条（两份信号的 send/monitor/server 三件套；第四份 clientScript 由地图注册表持有，编译器不发）

| n | genericId(nodeId) | 名称 | signalVersion | 关键 pin（type / compositePinIndex / 字面量 / 连线目标） |
| --- | --- | --- | --- | --- |
| 0 | 71 | When Entity Is Created | - | type=0 conn=->n2/k1#0; type=1; type=2 |
| 1 | 1 | Print String | - | type=0 conn=->n5/k1#0; type=6 str="qax-server-signal-armed" |
| 2 | 1610612738 | 复合:发送客户端脚本信号 | 3 | type=1 cpi=6 conn=->n4/k4#0; type=3 cpi=7 int=1111; type=0 cpi=4 str="qax_pong" |
| 3 | 319 | Get Specified Type of Entity on the Field | - | type=14 enum=1403; type=13 |
| 4 | 128 (cid=130) | Get Corresponding Value From List | - | type=13 conn=->n3/k4#0; type=3 int=0; type=1 |
| 5 | 1610612742 | 复合:监听信号 | 3 | type=0 cpi=13 conn=->n7/k1#0; type=0 cpi=44 str="qax_ping" |
| 6 | 1 | Print String | - | type=0 conn=->n11/k1#0; type=6 str="qax-server-signal-pong" |
| 7 | 1610612738 | 复合:发送客户端脚本信号 | 3 | type=1 cpi=6 conn=->n9/k4#0; type=3 cpi=7 int=0 conn=->n10/k4#0; type=0 cpi=4 str="qax_pong" |
| 8 | 319 | Get Specified Type of Entity on the Field | - | type=14 enum=1403; type=13 |
| 9 | 128 (cid=130) | Get Corresponding Value From List | - | type=13 conn=->n8/k4#0; type=3 int=0; type=1 |
| 10 | 200 | Addition | - | type=3 conn=->n6/k4#3; type=3; type=3 |
