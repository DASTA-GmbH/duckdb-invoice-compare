# DASTA Invoice Compare for DuckDB

Two versions of an invoice both show €100 before tax. One filter line fell from €60 to €55 and another rose from €40 to €45. A total check misses both changes.

`invoice_compare` matches structured invoice lines by invoice and line ID. It distinguishes offsetting amounts from a change of quantity or price basis at the same line net. Duplicate line IDs make the invoice comparison incomplete, so an accidental many-to-many join cannot inflate the result.

## Try it in DuckDB 2.0.1

Extract the source archive or clone the repository. Open a fresh in-memory DuckDB CLI session in its root and run these two commands.

```text
.read sql/invoice_compare.sql
.read examples/compare.sql
```

This runs the exact table macro embedded in the native extension. Use one method per database. The example creates two temporary tables with synthetic lines in opposite order.

| line_id | old_qty | new_qty | net_delta | invoice_net_delta | invoice_status |
| --- | ---: | ---: | ---: | ---: | --- |
| 10 | 12 | 11 | -5.00 | 0.00 | offsetting |
| 20 | 8 | 9 | 5.00 | 0.00 | offsetting |

To check the original XML values, download the two sample UBL files in the [English invoice walkthrough](https://www.dasta-gmbh.de/en/insights/e-invoice-viewer/) or the [German walkthrough](https://www.dasta-gmbh.de/wissen/e-rechnung-viewer/). The example uses one unit as the price base. The files are comparison fixtures.

Try a duplicate in the same session.

```sql
INSERT INTO revised_lines SELECT * FROM revised_lines WHERE line_id = '10';
SELECT line_id, line_status, new_count, invoice_status, invoice_net_delta
FROM invoice_compare('original_lines', 'revised_lines')
ORDER BY line_id;
```

Line 10 now has two candidates. Its revised details and net delta are NULL. Both rows say `incomplete` and neither reports an invoice delta.

## Bring your own tables

Pass the names of two existing tables or views as string literals. Prepare the lines with your parser or accounting system first. Each side may contain multiple invoices. Only the following columns participate.

| Column | Contract |
| --- | --- |
| invoice_id | Stable, nonblank key unique to the invoice across both snapshots. Include the supplier and series if numbers can repeat. |
| line_id | Unique within an invoice and stable across revisions. Preserve leading zeros by importing IDs as text. |
| currency | Three uppercase letters, one currency per invoice across both inputs. |
| unit_code | Nonblank quantity unit, such as C62. |
| quantity | Signed invoiced quantity. |
| unit_price | Price per price base. |
| price_base | Positive number of units covered by the price. Supply 1 only when the price is per single unit. |
| net_amount | Signed line net after line adjustments, excluding tax. |

Use text or exact decimal values. Quantity, price and base must fit DECIMAL(18,6), and net must fit DECIMAL(18,2). Additional trailing fractional zeros are accepted. Use a decimal point and omit grouping, currency symbols, positive signs and exponents. A floating-point source can already have lost precision. Use the default binary collation. ID whitespace is significant. A missing invoice key raises an error because the problem cannot be assigned to an invoice.

## Read the result

One row per invoice and line key, with the original and revised multiplicities in `old_count` and `new_count`. The two structs `old_line` and `new_line` hold normalized fields for a unique row on each side. Missing, invalid or ambiguous fields can be NULL. Check the status before using the values.

- `same`, `changed` and `unit_changed` describe paired rows. A unit change is flagged without converting quantities. Compare the struct fields to find the difference.
- `added` and `removed` use zero for the absent side of the net calculation. Renumbering appears as removal and addition.
- `missing_id`, `duplicate_id`, `invalid_value` and `mixed_currency` flag unusable lines in that priority order. Missing line IDs form one group per invoice. A currency conflict blocks deltas across the invoice.

`net_delta` is revised minus original. Each row repeats the invoice-level result. Take one `invoice_net_delta` per invoice, never the sum of that column across lines.

| invoice_status | Meaning |
| --- | --- |
| incomplete | At least one line cannot be compared. The invoice delta is NULL. |
| net_changed | The sum of line amounts changed. |
| offsetting | At least one nonzero line delta, with a zero sum. |
| same_net_changed_lines | Line details changed while every line delta was zero. |
| same | All compared fields match. |

The tool compares the supplied rows only. A missing line on both sides is invisible. It does not parse XML, validate tax rules, check payment totals, infer item identity or recalculate net amounts. Different names, discounts or tax terms outside the selected fields are not compared.

## Build the native extension

Use the DuckDB 2.0.1 source, Git, Make, CMake, Python 3 and a C++ compiler. From the project root on Linux, with enough memory to build DuckDB, run the following.

```sh
git clone --depth 1 --branch v2.0.1 https://github.com/duckdb/duckdb.git duckdb
git clone --depth 1 --branch v2.0-cyanoptera https://github.com/duckdb/extension-ci-tools.git extension-ci-tools
OVERRIDE_GIT_DESCRIBE=v2.0.1 CMAKE_BUILD_PARALLEL_LEVEL=2 make release
make test
```

The loadable file is under `build/release/extension/invoice_compare/`. The C++ ABI requires the matching DuckDB version and platform. The native module registers the fixed SQL definition at load time. The SQL-only route above works without installing an unsigned module. Tests are in `test/sql/invoice_compare.test`.

Independent community project by DASTA GmbH. MIT-0 license.
