# 查询与视图指南

## 筛选语义

一行在所有活动维度都通过时进入全局结果。视图的 `ignore` 表示去掉这些约束后再判断。分组键可以独立于索引，只有用作筛选或忽略条件的维度需要注册。

| 注册方法 | 可用条件 | 边界 |
| --- | --- | --- |
| category | OneOf | 单选传一个元素。空列表不匹配，重复值去重 |
| tags | OneOf、AllOf、NoneOf | 每条记录内的标签去重。后两者传空列表都匹配所有行 |
| number、optional_number、decimal | Range、Windows、Interval、AtLeast、Below、Missing、Present | 区间左闭右开。Windows 取并集，Interval 接收可空 Double 端点。decimal 的非有限值视为缺失 |
| 所有维度 | Any | 清除约束，包含缺失值 |

`select` 替换一维的约束。`apply` 只修改列出的维度，重复名称、未知名称、反向区间、非有限端点或条件类型不匹配均在提交前报错。`preview` 通过索引计算预期变化，不触发聚合回调。实际提交时 `apply` 自动选择索引或顺序扫描。两条路径都按最终可见性更新视图。触及行数包括仍被其他条件挡住的行，未必是进入行数和退出行数之和。

`records` 和 `page` 保持源顺序。`ordered` 返回数值索引页，支持空值置首、置尾、排除，相同值按原始位置排列。按字符串排序遵循 MoonBit 的 String 比较规则。记录位置从零开始，导入诊断行号从一开始。

## 视图生命周期

`group` 返回持续更新的 View，分组来源仍有行但全部被筛掉时，保留计数为零的分组。此时 sum 为零，mean、min、max 为空。彻底删除源记录后相应分组消失。`bins(include_empty=false)` 只取非空组。`top` 排除空组并用键打破同分，`breakdown` 单列剩余汇总。

`watch` 为每个消费者创建独立游标。初次 poll 默认返回所有当前标记。后续 poll 返回每个键从上次读取到当前的净变化。只跟踪 Bin 的可见字段，分布内部变化但这几个字段相同时不会产生补丁。`patch_bins` 会预检缓存的旧值，整个批次一致后才写入。消费者离开时调用 unwatch，否则游标会保留未读变化。停止维护视图用 `cube.detach(view)`，停止维护 Live 结果用 `cube.unsubscribe(handle)`。

视图停止更新后仍能读取最后的分组、分布和未读补丁。此时逐行缓存与投影函数由原实例释放。若界面只需要汇总，保存 `view.bins()` 即可，也可以释放视图本身。若多个图表共享视图，单个消费者退出时只调用 `view.unwatch(cursor)`，最后一个消费者退出后再停止维护视图。

切换数据集可直接调用 `cube.replace(rows)`，维度定义、现有筛选条件和活动视图均保留。如果仍有未读游标，库会保留计算净变化所需的初始状态，直到对应消费者调用 `poll` 或 `unwatch`。

```moonbit
let cursor = colors.watch(include_empty=false)
let cache = Map([])
assert_true(@cf.patch_bins(cache, colors.poll(cursor).unwrap()))
ignore(c.select("price", Range(40, 60)))
let changes = colors.poll(cursor).unwrap()
assert_true(@cf.patch_bins(cache, changes))
ignore(colors.unwatch(cursor))
```

自定义 reduce 和 group_reduce 的初始值需要每次重新创建，insert 与 retract 需针对多重集合互为逆操作，不能依赖遍历顺序。finish 返回可变容器时应复制。可参考 [分组比率](../grouped.mbt) 和 [回调测试](../live_test.mbt)。

## 统计精度和维护成本

延迟告警可参考 [日志示例](../examples/logs/main.mbt) 的 nearest(0.95)，它取按秩选出的原始观测值。quantile(0.95) 在相邻观测间线性插值，两者在小样本上会有差异。

在 100 个不同且升序排列的观测值中，`nearest(0.07)` 返回第 7 个。对 101 个观测值，`quantile(0.07)` 恰好落在第 8 个。两者在秩边界按分数比较，避免直接乘法把结果推到相邻位置。截尾均值每端删除向下取整的观测个数。箱线图用放大 8 倍的整数边界比较原始 Int64 观测，落在边界上的点包含在须内，最后才把四分位数转换为 Double。

moments 和 group_moments 为每个不同的有效数对保留出现次数。撤销离群值使二阶矩骤降时，下次读取会从剩余数对合并重算，避免原始偏差掩盖剩余数据的变化。读取成本在这种情况下与不同数对的数量成正比。仍应避免使用使平方项超出 Double 范围的量纲。

## 临时查询与比较

- query 默认查询整个数据源，selected_only 才叠加当前筛选。count_rule 和 segments 默认在当前筛选内统计，可通过 ignore 放宽。Every 空数组为真，Either 空数组为假。嵌套深度超过 128 会报错。
- cohort 捕获选中行的位置及引用，scenario 捕获假设一项编辑已应用的结果。append 保持位置有效。replace、实际删除、reindex 或主键更新会更换代次。不同代次用 diff_rows 按业务主键比较。
- segments 的 pairs 允许一个人同时出现在多对分组中。intersections 按完整成员组合划分，每人只出现一次。allocate 按显式优先级分配，防止重复触达。
- impacts 显示单独清除某项可以恢复多少行。relaxations 只搜索已观察到的阻挡组合，默认最多评估 128 个候选，结果不保证全局最优。

## 保存状态与刷新

bookmark 只保存维度名称、分类和条件。decode 检查格式，restore 再核对维度与约束。相同的名称和种类无法判断业务含义是否变化，应用升级时请自行管理数据版本。书签可能包含业务标签。history 只撤销筛选，不回滚追加的数据。直接改变条件后用 rebase 建立新基线。

mutate 支持 Insert、Update、Put、Delete，同一批次不可重复操作同一个键。sync 接收完整权威快照，未在新快照中出现的旧键会删除。增量数据请用 append 或 mutate。audit 检查索引投影、可见掩码、全局计数和常规分组统计，不检查任意用户回调的内部状态。

## 导入与出表

table.Schema 按声明投影 JSON。Integer 仅接受十进制整数形式，Fixed 接受普通十进制 JSON 数字或字符串，拒绝指数、超出指定小数位数和溢出。负金额有效。Fixed(2) 对应分，使用 format 还原。可空文本映射为零或一个标签，空字符串和缺失值不同。默认拒绝坏行，partial=true 显式接收合格部分。按键同步始终禁止部分接收。Schema 生成的访问函数和 Table.cube 仅用于同一列定义的记录。

### 局部变更和完整快照

`Table::patch` 接收与原表相同列定义的完整记录，按非空文本列匹配。已有键原位更新，新键按输入顺序追加。下面的调用取自[可执行示例](../examples/orders/main.mbt)。

```mbt
let changes =
  #|{"id":"A","region":"East","day":1,"amount":"24.00","tags":["sale"]}
  #|{"id":"F","region":"East","day":3,"amount":"-1.25","tags":["refund"]}
let applied = source.patch("id", schema.lines(changes), remove=["D"])
```

`applied` 返回插入、更正、删除的键与变更前后的可见行数。空批次配合 `remove` 可单独撤单。空批次且无删除操作时保留全部记录。只有确认上游提供全部有效订单时才使用 `sync`，它会删除输入中不再出现的键。两种操作都会先检查完整批次和主键唯一性。局部变更中的删除目标不存在时返回 `MissingRow(id)`。

### 报表计算

report.Frame 在读取时建立快照，不随筛选自动刷新。label 列和可空数字列分离。lookup_metrics 按复合标签做左连接，右侧必须唯一。summary 运算跳过空值，零分母和负数平方根返回空。窗口按指定字段排序并把结果写回原行。MovingMean 和 MovingTotal 的第三个参数是窗口内需要的最少有效观测数。Interpolate 按行位置插值，不外推。wider 默认限制输出一百万格，重复坐标需先用 summarize 归并。
