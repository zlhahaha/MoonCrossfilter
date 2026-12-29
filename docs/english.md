# MoonCrossfilter

[Open the interactive dashboard](https://zlhahaha.github.io/MoonCrossfilter/) · [Explore tea sales in the North region](https://zlhahaha.github.io/MoonCrossfilter/#1-2-6-14)

A pure MoonBit library for linked analytics. Register categorical, tag or numeric dimensions on immutable rows. Apply filters as a batch. Each live view decides which filters it ignores, so a color chart can keep showing alternatives while the results list shows only red products.

Install with `moon add zlhahaha/mooncrossfilter`. Copy [the example manifest](../examples/shop/moon.pkg) and [main program](../examples/shop/main.mbt) into an executable package. The example returns one matching product and three available colors.

From a checkout with MoonBit 1.0.0-rc3 or later, run the following commands.

```sh
moon check --deny-warn
moon build
moon test
moon run examples/shop
moon run examples/orders
moon build --release --target js examples/dashboard
node web/package.mjs
```

Open `_build/demo.html` locally. The dashboard starts with 12,000 synthetic orders. Download the four-row example under **格式与样例** and import it with **导入 JSON**. The net total is 49.75. Select 华东 then 咖啡 to see an empty result. Clear just the product constraint to recover two rows worth 10.00 after the refund. The dashboard accepts local UTF-8 JSON arrays with region, item, day (1–30) and amount (up to two decimal places). Local imports disable sharing. The selected rows can be exported and reloaded. Only the browser bridge and display use JavaScript. Node.js is needed to package the single-file demo.

## Data model

- All ranges are half-open. Any clears a filter. OneOf with no choices matches nothing. AllOf and NoneOf accept every row when their arguments are empty.
- Groups retain zero bins while the source still has the key. Snapshot results are detached. Release views with detach, custom reducers with unsubscribe and chart cursors with unwatch.
- Append preserves source positions. Deletion and replacement rebuild indexes. Compare different source generations by application key.
- Use the [table package](../table/pkg.generated.mbti) for typed JSON and NDJSON. Strict import rejects the entire batch on row errors. Decimal strings in Fixed columns are converted to exact signed 64-bit units.
- The [report package](../report/pkg.generated.mbti) operates on immutable snapshots. It supports composite lookups, weighted summaries, reshaping, derived metrics and partitioned windows. Analytical fields use Double.

## Updating orders by key

Use `source.patch("id", batch, remove=["D"])` for a delivery of complete changed rows. Existing keys keep their positions, new keys append and unmentioned orders stay in place. Use `sync` for an authoritative snapshot that should remove absent keys. Both operations reject a batch with invalid rows or duplicate keys. An unknown removal target raises `MissingRow(id)` before any changes. Run `moon run examples/orders` to see a correction, a refund and a cancellation applied together.

## Limits

One in-memory cube supports 64 dimensions. Use pure projections and immutable records. Never re-enter the cube from callbacks. Keep exact sums within Int64. Starting with 0.2.0, select and apply automatically choose indexed updates or a sequential scan based on estimated membership changes. Use `apply_with(edits, Auto)` to inspect the chosen path or pass `Indexed` or `Scan` for controlled comparisons. Run `moon run examples/compare --release --target js` to benchmark all three policies against the same independent reference results.

See the [public API](../pkg.generated.mbti), [tests](../scenario_test.mbt) and [license](../LICENSE).

## Independent verification

After building the dashboard with the command above, run `node tools/check-sqlite.mjs` with Node.js 24. The test independently recomputes the totals, all three self-excluding facets, transition counts and recovery suggestions with SQLite. It also checks exported rows against the input in source order. Neither the library nor the dashboard needs a database at runtime.

## Long-lived dashboards

Close each consumer with `view.unwatch(cursor)`. When the view is no longer shared, `cube.detach(view)` releases the per-row update cache while keeping the last aggregates and unread patches available. Use `cube.unsubscribe(handle)` for a custom reduction. Build `moon build --release --target js examples/lifecycle` and run `node --expose-gc tools/check-lifecycle.mjs 12` to measure retained V8 heap across repeated switches from 50,000 to 16 rows.

## Analyze a Mooncakes index

Run `moon update`, then `moon build --release --target js examples/registry` and `node tools/registry-report.mjs 2026-11 Apache-2.0`. The example reads public release metadata from the local Git index, skips yanked and undated versions, and shows monthly versions, active modules and the 95th percentile of releases per active module. The license facet retains alternatives. SQLite checks both summaries and every license count. For a separate index checkout, supply its path as the third argument.

Append `--bench` to compare indexed, scanned and automatic edits with an in-memory SQLite database indexed on day and license. The script measures setup separately and checks each license count against a direct pass over the same records. It prints the median time per edit in microseconds for rolling weeks, year-to-date changes and a mix of both.
