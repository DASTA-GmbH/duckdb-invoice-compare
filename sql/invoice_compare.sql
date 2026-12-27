-- Compare two snapshots of invoice lines. Each invoice_id must identify
-- one invoice across both snapshots (include the supplier in the key).
CREATE MACRO invoice_compare(old_table, new_table) AS TABLE
WITH ic_input AS (
    -- Convert before UNION so different decimal scales cannot silently
    -- coerce one side to a lower precision or convert text IDs to numbers.
    SELECT 0 AS side, invoice_id::VARCHAR AS doc, line_id::VARCHAR AS id,
           currency::VARCHAR AS ccy, unit_code::VARCHAR AS uom,
           quantity::VARCHAR AS qty, unit_price::VARCHAR AS price,
           price_base::VARCHAR AS basis, net_amount::VARCHAR AS net
    FROM query_table(old_table)
    UNION ALL
    SELECT 1, invoice_id::VARCHAR, line_id::VARCHAR, currency::VARCHAR,
           unit_code::VARCHAR, quantity::VARCHAR, unit_price::VARCHAR,
           price_base::VARCHAR, net_amount::VARCHAR
    FROM query_table(new_table)
), ic_rows AS (
    SELECT side,
           CASE WHEN doc IS NULL OR NOT regexp_matches(doc, '[^[:space:]\p{Z}\x{0085}\x0B]')
                THEN error('invoice_compare requires a nonblank invoice_id')
                ELSE doc END COLLATE "binary" AS invoice_id,
           CASE WHEN regexp_matches(id, '[^[:space:]\p{Z}\x{0085}\x0B]') THEN id END COLLATE "binary" AS line_id,
           struct_pack(
               currency := CASE WHEN regexp_full_match(ccy, '[A-Z]{3}') THEN ccy END,
               unit_code := CASE WHEN regexp_matches(uom, '[^[:space:]\p{Z}\x{0085}\x0B]') THEN uom END,
               quantity := CASE WHEN regexp_full_match(qty, '-?[0-9]+([.][0-9]{1,6}0*)?')
                                THEN try_cast(qty AS DECIMAL(18,6)) END,
               unit_price := CASE WHEN regexp_full_match(price, '-?[0-9]+([.][0-9]{1,6}0*)?')
                                  THEN try_cast(price AS DECIMAL(18,6)) END,
               price_base := CASE WHEN regexp_full_match(basis, '[0-9]+([.][0-9]{1,6}0*)?')
                                  THEN try_cast(basis AS DECIMAL(18,6)) END,
               net_amount := CASE WHEN regexp_full_match(net, '-?[0-9]+([.][0-9]{1,2}0*)?')
                                  THEN try_cast(net AS DECIMAL(18,2)) END
           ) AS detail
    FROM ic_input
), ic_grouped AS (
    -- Collapse by key before pairing. Never multiply repeated invoice lines.
    SELECT invoice_id, line_id,
           count(*) FILTER (side = 0) AS old_count,
           count(*) FILTER (side = 1) AS new_count,
           CASE WHEN old_count = 1 THEN first(detail) FILTER (side = 0) END AS old_line,
           CASE WHEN new_count = 1 THEN first(detail) FILTER (side = 1) END AS new_line,
           bool_or(detail.currency IS NULL OR detail.unit_code IS NULL
                   OR detail.quantity IS NULL OR detail.unit_price IS NULL
                   OR coalesce(detail.price_base, 0) <= 0
                   OR detail.net_amount IS NULL) AS invalid_value,
           min(detail.currency) AS min_ccy, max(detail.currency) AS max_ccy
    FROM ic_rows
    GROUP BY invoice_id, line_id
), ic_checked AS (
    SELECT *, min(min_ccy) OVER doc_window <> max(max_ccy) OVER doc_window AS mixed_currency
    FROM ic_grouped
    WINDOW doc_window AS (PARTITION BY invoice_id)
), ic_changes AS (
    SELECT invoice_id, line_id, old_count, new_count, old_line, new_line,
           CASE WHEN line_id IS NULL THEN 'missing_id'
                WHEN old_count > 1 OR new_count > 1 THEN 'duplicate_id'
                WHEN invalid_value THEN 'invalid_value'
                WHEN mixed_currency THEN 'mixed_currency'
                WHEN old_count = 0 THEN 'added'
                WHEN new_count = 0 THEN 'removed'
                WHEN old_line.unit_code COLLATE "binary" <> new_line.unit_code THEN 'unit_changed'
                WHEN old_line = new_line THEN 'same'
                ELSE 'changed' END AS line_status
    FROM ic_checked
), ic_deltas AS (
    SELECT *,
           CASE WHEN line_status IN ('added','removed','same','changed','unit_changed')
                THEN coalesce(new_line.net_amount, 0)::DECIMAL(19,2)
                   - coalesce(old_line.net_amount, 0)::DECIMAL(19,2) END AS net_delta
    FROM ic_changes
), ic_totals AS (
    SELECT *,
           CASE WHEN count(net_delta) OVER doc_window = count(*) OVER doc_window
                THEN sum(net_delta) OVER doc_window END AS invoice_net_delta,
           bool_or(net_delta <> 0) OVER doc_window AS any_move,
           bool_or(line_status <> 'same') OVER doc_window AS any_change
    FROM ic_deltas
    WINDOW doc_window AS (PARTITION BY invoice_id)
)
SELECT invoice_id, line_id, line_status, old_count, new_count, old_line, new_line,
       net_delta, invoice_net_delta,
       CASE WHEN invoice_net_delta IS NULL THEN 'incomplete'
            WHEN invoice_net_delta <> 0 THEN 'net_changed'
            WHEN any_move THEN 'offsetting'
            WHEN any_change THEN 'same_net_changed_lines'
            ELSE 'same' END AS invoice_status
FROM ic_totals;
