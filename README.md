# MoonCrossfilter

[![CI](https://github.com/zlhahaha/MoonCrossfilter/actions/workflows/ci.yml/badge.svg)](https://github.com/zlhahaha/MoonCrossfilter/actions/workflows/ci.yml) · [Mooncakes](https://mooncakes.io/docs/zlhahaha/mooncrossfilter) · [Apache-2.0](LICENSE) · [English guide](docs/english.md)

用一批本地数据驱动多个联动视图。纯 MoonBit 实现，只依赖标准库。可用于商品筛选、运营看板和日志分析。

例如用户选中红色，还把价格限定在 20 到 60 元之间。商品列表只剩一件红色商品。颜色栏仍然要显示同价区间内蓝色和绿色各有几件，否则用户必须先取消选择才能比较。MoonCrossfilter 让列表和颜色栏共享索引，给颜色栏设置 `ignore=["color"]` 即可。

**[打开在线演示 ↗](https://zlhahaha.github.io/MoonCrossfilter/)**　·　[直接查看北区茶饮](https://zlhahaha.github.io/MoonCrossfilter/#1-2-6-14)　·　[性能与验证](docs/design.md)　·　[版本记录](CHANGELOG.md)

无需安装。试着在日期图上拖选一段时间，再点选地区和商品。顶部汇总随选择变化，各分组保留同类选项，方便比较。示例数据支持分享筛选链接。也可以[导入自己的订单](#用自己的订单验证)。

[![门店销售联动看板，北区茶饮在 6 至 14 日共 342 单，点击在线体验](docs/dashboard.png)](https://zlhahaha.github.io/MoonCrossfilter/#1-2-6-14)

## 从零运行

开发和验证用 [MoonBit](https://www.moonbitlang.com/download/) 1.0.0-rc3，建议使用该版本或更新的稳定工具链。使用已发布的包时，在自己的模块根目录执行以下命令。

```sh
moon add zlhahaha/mooncrossfilter
```

在可执行包的 `moon.pkg` 中导入库。

```moonbit
import {
  "zlhahaha/mooncrossfilter" @cf,
}

pkgtype(kind: "executable")
```

把下列内容放到同一目录的 `main.mbt`。若可执行包在 `cmd/main`，执行 `moon run cmd/main`。

```moonbit
///|
fn main {
  let products = [("Red", 30), ("Blue", 40), ("Red", 80), ("Green", 55)]
  let c = @cf.Cube::new(products)
  c.category("color", p => p.0)
  c.number("price", p => p.1)
  let colors = c.group(p => p.0, ignore=["color"])
  let change = c.apply([("color", OneOf(["Red"])), ("price", Range(20, 60))])
  println("Selected \{c.count()} of \{c.size()} (removed \{change.exited})")
  for b in colors.bins() {
    println("\{b.key} \{b.count}")
  }
  assert_true(c.count() == 1 && colors.get("Blue").unwrap().count == 1)
}
```

输出按 MoonBit 原生字符串比较顺序排列，先比较长度，再比较相同长度的内容。

```text
Selected 1 of 4 (removed 3)
Red 1
Blue 1
Green 1
```

## 在仓库复现

```sh
git clone https://github.com/zlhahaha/MoonCrossfilter.git
cd MoonCrossfilter
moon version --all
moon check --deny-warn
moon build --deny-warn
moon test --deny-warn
moon run examples/shop
moon run examples/refine
moon run examples/sales
moon run examples/logs
moon run examples/orders
```

| 示例 | 可观察的结果 |
| --- | --- |
| [商品](examples/shop/main.mbt) | 结果一条，三个颜色都有候选 |
| [零结果恢复](examples/refine/main.mbt) | 核对放宽条件的预览，保留预算与蓝色，仅移除棉质标签就能找到商品 C |
| [交易](examples/sales/main.mbt) | 月份筛选、负数退款、追加记录、恢复查询和净额榜 |
| [日志](examples/logs/main.mbt) | 限定时间段及 5xx 故障，比较 API 和数据库的 P95，再用书签在另一实例复查 |
| [订单报表](examples/orders/main.mbt) | 逐行导入，拒绝金额精度超限的第 5 行。东区 37.50，西区 10.00，西区相对基线增长 25% |
| [门店看板](examples/dashboard/main.mbt) | 导入、筛选、恢复和导出订单，实时显示执行路径和变化行数 |
| [Mooncakes 发布统计](examples/registry/main.mbt) | 对本机的真实索引按月份和许可证筛选，并用 SQLite 核对模块数和发布频次 P95 |
| [切换数据与释放视图](examples/lifecycle/main.mbt) | 反复更换数据源，关闭游标和聚合，确认停止更新的图表仍可读取 |
| [性能对照](examples/compare/main.mbt) | 用 10 万行数据比较自动选择、固定索引和固定扫描，逐轮核对全部分组与进出行数 |

### 用自己的订单验证

在[在线演示](https://zlhahaha.github.io/MoonCrossfilter/)中点击「格式与样例」，下载含退款的样例，然后点「导入 JSON」。数据只在当前页面处理，导入后会关闭链接分享。可以按以下步骤核对结果。

1. 四条记录合计 49.75 元。选择华东后有两条，12.50 元减去 2.50 元退款，净额为 10 元。
2. 再选咖啡，结果为零。点击「放宽商品」找回两条记录，华东条件仍生效。这些建议由 `Cube::relaxations` 根据当前数据计算。
3. 导出匹配订单再导入，应仍是两条、10 元。将任一金额改为 `"1.005"` 后再导入，会提示错误所在行，保留当前数据与筛选。

输入为 UTF-8 JSON 数组，包含 `region`、`item`、`day` 和 `amount` 四个字段。日期为 1 至 30 的整数，金额单位为元，最多两位小数。看板支持 4 MiB 以内、最多 50,000 条记录，地区和商品各最多 20 种。这些约束由[演示应用](examples/dashboard/orders.mbt)设定。

### 打开离线看板

安装 Node.js 22 或更新版。以下命令生成一个无需服务器的 HTML 文件，双击 `_build/demo.html` 即可。也可下载 [CI](https://github.com/zlhahaha/MoonCrossfilter/actions/workflows/ci.yml) 中的 `MoonCrossfilter-demo` 工件。

```sh
moon build --release --target js examples/dashboard
node web/package.mjs
```

初始界面显示 12,000 单、276,051 元。点击北区，订单数变为 3,009，其他地区仍有备选计数。再选茶并拖动日期，商品栏只受地区和日期约束，日期柱形只受地区和商品约束。点击重置恢复全量。示例中的 JavaScript 负责页面展示和调用，索引、筛选和聚合由 MoonBit 执行。

## 选择接口

| 包 | 何时使用 | 入口 |
| --- | --- | --- |
| [核心库](pkg.generated.mbti) | 已有结构体或元组，希望直接建索引 | `Cube::new`、`apply`、`group`、`preview` |
| [table](table/pkg.generated.mbti) | 输入为 JSON 数组或逐行 JSON，需要字段校验和定点金额 | `Schema::new`、`decode`、`lines`、`bind` |
| [report](report/pkg.generated.mbti) | 对分组结果继续算占比、排名、环比和滚动指标 | `Frame::bins`、`lookup_metrics`、`window`、`summarize` |

子包通过同一模块安装，在 `moon.pkg` 的 import 中按需加入 `"zlhahaha/mooncrossfilter/table"` 或 `"zlhahaha/mooncrossfilter/report"`。完整组合用法见 [orders](examples/orders)。

- **筛选**　分类单选或多选、标签任一匹配或全部匹配、排除标签、整数范围、多个区间并集、小数区间、空值。跨维度默认取交集，复杂的或、非与阈值条件可用 `Rule`。
- **联动**　每个视图可以忽略任意已注册维度。可预览进出行、解释某一行被哪些条件排除、给空结果寻找放宽方案，并为多个前端分别读取分组变化。
- **统计**　计数、和、极值、均值、分位数、Top-K、精确去重、直方图、透视表、层级汇总、时间序列、配对统计、自定义可撤销聚合。
- **数据维护**　追加、替换、删除、按主键批量更新、快照比较、查询书签、撤销重做和索引一致性检查。

### 订单更新选哪个接口

| 收到的内容 | 接口 | 未提及的旧订单 |
| --- | --- | --- |
| 新增的一批订单 | `append` | 保留，直接追加输入行 |
| 更正、新增和撤单 | `patch` | 保留，只有 `remove` 指定的键会被删除 |
| 上游提供的完整快照 | `sync` | 删除快照之外的键 |

运行 `moon run examples/orders`。[订单示例](examples/orders/main.mbt)在筛选后撤销条件，再将 A 的金额更正为 24.00 元，新增退款 F 并撤销 D。未出现在变更单中的 C 保留，东区净额变为 35.25 元。每次传入完整的订单行。若任一行不合法、同一键出现两次或撤单目标不存在，整批拒绝，现有视图保持原样。

## 自动选择筛选策略

自 0.2.0 起，原有 `select` 和 `apply` 自动选择执行方式。拖动一小段距离时只访问进出区间的记录，跨区间跳转时可切换到顺序扫描。判断依据是预计有多少行会改变匹配状态。例如从前半段切换到后半段，结果总数相同，但每一行的匹配状态都发生了变化。

需要观察决策时可在上面的示例里使用 `let (change, path) = c.apply_with([("price", Range(40, 90))], Auto)`。返回的 `path` 为 `Indexed` 或 `Scan`。也可传入这两种策略进行对照。

在 [10 万行复现实验](docs/design.md) 中，JavaScript 上两段不相交窗口的切换耗时从 0.1.1 的每次 9.22 ms 降至 1.21 ms。混合序列中，自动策略在 20 次操作中各调用索引和扫描 10 次。

## 运行环境与数据维护

单进程内存计算，最多 64 个筛选维度。记录本身按引用共享，访问函数应稳定且无副作用。不要在聚合回调中修改同一实例。金额请使用最小单位整数，调用方需保证和与中间结果在 Int64 范围内。报表层使用 Double，超大整数的精确展示请使用源分组和 `Schema::format`。

删除或修改已有记录会重建索引，纯追加会合并排序后的新数据。详见 [接口语义](docs/guide.md) 和 [实现、复杂度与实测](docs/design.md)。

## 用 SQLite 复核联动结果

安装 Node.js 24，运行以下命令即可用独立 SQL 查询验证浏览器实际加载的 MoonBit 发布构建。SQLite 用于独立校验与基准对照，库和看板无需数据库。

```sh
moon build --release --target js examples/dashboard
node tools/check-sqlite.mjs
```

[对照程序](tools/check-sqlite.mjs)向两个引擎输入相同的 4,096 条合成订单，逐步核对 256 次筛选的净额、订单数、各维分布、变化行数及空结果恢复建议，定期比对导出的完整订单和顺序。详见[验证方法与性能实验](docs/design.md)。

## 在真实数据上复现

本地有 Git、MoonBit 和 Node.js 24 时，可以直接分析 Mooncakes 上某月的发布活动。以下命令会更新本地索引，只输出汇总数据。

```sh
moon update
moon build --release --target js examples/registry
node tools/registry-report.mjs 2026-11 Apache-2.0
```

[MoonBit 示例](examples/registry/main.mbt)先选中月份，再选中许可证。月内发布量和活跃模块数随之变化，许可证分组保留当月所有选项。每个模块发布版本数的 P95 使用最近秩法。脚本通过 SQL 分别校验两次选择和所有许可证分组，成功时输出 `"sqlite": "passed"`。

2026 年 11 月的[一次实测](docs/design.md#mooncakes-发布统计)中，6,405 个版本来自 1,552 个活跃模块。可替换月份或许可证，索引更新后计数可能变化。

命令末尾加 `--bench` 可在同一份索引上测试周窗口平移、年内大范围切换和混合操作。输出包含准备时间、每次查询的耗时中位数及自动扫描次数。脚本对照强制索引、强制扫描、自动策略和带索引的 SQLite，逐项校验各许可证的计数。见[基准步骤与样本](docs/design.md#真实发布记录的窗口切换)。

## 长时间运行的看板

图表销毁时用 `unwatch`、`detach` 和 `unsubscribe` 分别停止游标、分组和自定义聚合。见[使用说明](docs/guide.md)。用 Node.js 24 可以复现[数据源切换实验](docs/design.md#数据源切换与视图释放)，检查从 50,000 行切回 16 行后的堆占用。

```sh
moon build --release --target js examples/lifecycle
node --expose-gc tools/check-lifecycle.mjs 12
```

## 测试和贡献

```sh
moon fmt --check
moon info
git diff --exit-code
moon test --target wasm
moon test --target wasm-gc
moon test --target js
moon test --target native
moon test --target all --release --deny-warn
moon coverage analyze -p zlhahaha/mooncrossfilter
moon coverage analyze -p zlhahaha/mooncrossfilter/table
moon coverage analyze -p zlhahaha/mooncrossfilter/report
node tools/size.mjs
```

Native 依赖本地 C 工具链，JS 使用 Node.js。提交前同步生成的接口文件。单元测试之外，[1,000 轮扫描对照](differential_test.mbt) 和 [500 轮混合事务](scenario_test.mbt) 使用固定种子，可复现失败。覆盖率按包统计，示例由 CI 单独运行。

## 参考与许可

采用 [Apache-2.0](LICENSE)。本项目独立实现，概念参考 [Crossfilter](https://github.com/crossfilter/crossfilter)（[Apache-2.0](https://github.com/crossfilter/crossfilter/blob/master/LICENSE)）与 [Vega CrossFilter](https://vega.github.io/vega/docs/transforms/crossfilter/)（[Vega 许可](https://github.com/vega/vega/blob/main/LICENSE)）。未移植上述项目的代码，也不捆绑其数据或运行时。看板和单元测试使用合成样本。发布统计读取用户本地的 Mooncakes 公开索引元数据，仓库不打包索引或第三方源码。

与 [MoonDash](https://github.com/moonbitstack/moondash) 的图表选区和 [moondata](https://github.com/moonbitstack/moondata) 的表格分组存在功能交集。本库独立维护跨交互的行索引、各视图的排除条件和可撤销统计，可由不同界面共享同一批数据。
