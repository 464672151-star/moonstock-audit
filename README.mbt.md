# MoonStock · Inventory ledger audit

MoonStock reconstructs stock at a chosen day, reports import duplicates and conflicting movement IDs, and calculates reorder quantities. It is for small teams who exchange inventory exports and need a transparent reconciliation before restocking. This is an independent open-source utility, not a commissioned warehouse system.

The audit runs in **MoonBit** with standard-library dependencies only. Quantity strings preserve 64-bit whole-unit arithmetic across native, Wasm GC and JavaScript backends. The offline HTML embeds the compiled engine, so no web server, account, external API, or data upload is needed.

## Quick start

Open `dist/moonstock.html` locally in a modern browser. It includes an illustrative ledger that intentionally contains a repeat import, a future receipt, an impossible shipment and a count variance. Run an audit, edit the JSON or import a JSON file, and export a complete report. The demo accepts up to 2 MB of input; larger files can use the CLI.

Build from source with MoonBit 0.1.20261218 (tested) and Node.js 24 (or recent Node supporting BigInt), then:

```sh
moon check --target native --deny-warn
moon test --target native --deny-warn
moon test --target wasm-gc --deny-warn
moon test --target js --deny-warn
node scripts/build.mjs
node scripts/test-engine.mjs
node scripts/audit.mjs examples/sample.json
```

CLI exit codes: 0 = no fatal or rejected events; 1 = report generated but rejected movements require review; 2 = invalid import, opening or other CLI error. The sample intentionally exits 1. Pipe input through stdin using `node scripts/audit.mjs -`. For small JSON inputs, native CLI: `moon run cmd/main --target native -- '{"as_of":20261231,"opening":[],"movements":[]}'`. The MoonBit typed API exposes `audit(Input) -> Report` and `audit_json(String) -> String`.

## CSV from Excel or other inventory tools

Export two UTF-8 CSV files with the exact opening and movement column names shown in the example files, in any order. Values such as SKU 001 and quantities above 2^53 remain strings. Dates accept YYYY-MM-DD or YYYYMMDD; malformed CSV, missing columns and noninteger sequences are rejected instead of guessed. Do not use a spreadsheet to merely reformat already-truncated codes or quantities. The same MoonBit engine validates stock movements.

```sh
node scripts/csv-audit.mjs examples/opening.csv examples/movements.csv 2026-12-31
node scripts/test-csv.mjs
```

The CSV example yields the same report (exit 1, deliberately rejected movement) as the JSON example. This is a strict mapped CSV import, not arbitrary ERP mapping.

## Data contract

An opening balance represents stock immediately before the earliest included movement. Each SKU/location combination must be explicitly declared once, including zero-stock destinations. Keys are case sensitive. IDs and keys must be nonempty, trimmed, and no longer than 128 characters. Every quantity is a non-negative decimal string, at most 19 digits and within signed Int64 (max 9223372036854775807); no fractional or negative quantities. The target must be at least the threshold.

```json
{
  "as_of": 20261231,
  "opening": [
    {"sku":"SKU-1","location":"A","quantity":"20","threshold":"5","target":"25"},
    {"sku":"SKU-1","location":"B","quantity":"0","threshold":"5","target":"25"}
  ],
  "movements": [
    {"id":"X-1","day":20261231,"sequence":1,"sku":"SKU-1","kind":"transfer","from":"A","to":"B","quantity":"6"}
  ]
}
```

Dates use integer YYYYMMDD (Gregorian years 1900–9999); sequence is a nonnegative Int32. Receipts require empty source, issues and counts empty destination. Transfers require both known locations of the same SKU and different endpoints. Receipts, issues and transfers must be strictly positive. Physical counts may be zero; they are observations, never implicit adjustments.

## Audit rules

1. Reject bad opening metadata or duplicate positions as a fatal error. Do not emit misleading partial balances.
2. Validate movement date, sequence and ID. Valid future rows are excluded **before** deduplication to prevent future information influencing an earlier snapshot. Rows with invalid date/sequence/ID get a rejection record rather than entering ID grouping.
3. Among eligible rows, exact repeated payloads are counted once. If a valid ID occurs with different payloads, reject the whole ID. Conflict rejection references the earliest chronological variant, and duplicate count includes repeats of any exact variant. IDs are global, not per SKU. Different decimal formatting is a different payload.
4. Execute remaining movements in day, sequence, then ID order. Two valid locations are updated atomically for a transfer; insufficient stock or overflow rejects it without changing either location. Movement violations do not stop unrelated valid records.
5. Record physical count as observed minus ledger balance; no adjustment. Sort balance positions and audit events deterministically. When balance is at or below threshold, suggest enough whole units to reach target if target is higher.

All JSON fields shown are required. Unknown keys are ignored by the derived decoder. Duplicate JSON object keys are rejected. Invalid JSON/schema yields a fatal report. Output quantities (including count variance) are decimal strings. A clean report means only that this input passes the defined rules, not that physical or accounting records have been independently verified.

## Verification

22 tests on each of native, Wasm GC, and JS backends, covering chronology, conflicts, duplicate opening, dates, overflow, exact integers above 2^53, count variance, atomicity, and reorder rules. An independent Node BigInt oracle tests 600 randomized ledgers with 100 source movements each plus exact duplicate inserts and permutation equivalence. The public sample reconstructs East tea to 13, West tea to 5 (suggest 25), East boxes to 17; one rejection, one duplicate, one future event, one count variance (-1). No actual inventory or customer information is included.

## Limits

No currency valuation, fractional units, adjustments, opening date inference, barcode integration, automatic supplier orders, concurrency/network service, digital signatures, or arbitrary ERP import mapping. It does not check source authenticity. Use appropriately mapped data, verify all rejection and variance records, and have responsible staff approve stock adjustments or orders.

## 中文说明

这是用 MoonBit 编写的离线库存流水审计工具。不是财务软件或自动下单系统。通过示例 JSON 或严格列名的 UTF-8 CSV 导入期初库存和进出库/调拨/盘点流水，按日期、序号、ID确定顺序；重复流水只计一次，冲突 ID 隔离；调拨两端同时更新，超库存或整数溢出均不执行；盘点差异仅提示不自动调账；按期末库存和补货规则形成建议。金额、个人隐私、第三方授权数据均不需要。先运行演示，核对拒绝记录，再将自己有权使用的真实库存导出映射为示例 JSON 或 CSV 格式。

## License

Apache-2.0. Core MoonBit code and UI are original for this project. The compiled distribution includes MoonBit standard library/compiler output; retain the accompanying notices and source license. The local MoonBit module namespace is moonstock/audit; the source repository is linked in moon.mod. This module has not been registered on a package registry.

For optional DOM smoke tests: `npm ci --ignore-scripts && npm test`. The DOM test uses jsdom with the compiled offline HTML (sample, input invalidation, errors, recovery, safe rendering and report export). Real mobile/browser layout and device testing are still pending.

## Development note

Initial publication of an independently developed, AI-assisted MoonBit utility. For reproducibility, see the build and test steps above.
