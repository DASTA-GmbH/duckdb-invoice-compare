CREATE TEMP TABLE original_lines AS
SELECT * FROM (VALUES
    ('DEMO-100', '10', 'EUR', 'C62', 12, 5.00, 1, 60.00),
    ('DEMO-100', '20', 'EUR', 'C62',  8, 5.00, 1, 40.00)
) AS t(invoice_id, line_id, currency, unit_code, quantity, unit_price, price_base, net_amount);

CREATE TEMP TABLE revised_lines AS
SELECT * FROM (VALUES
    ('DEMO-100', '20', 'EUR', 'C62',  9, 5.00, 1, 45.00),
    ('DEMO-100', '10', 'EUR', 'C62', 11, 5.00, 1, 55.00)
) AS t(invoice_id, line_id, currency, unit_code, quantity, unit_price, price_base, net_amount);

SELECT line_id, old_line.quantity AS old_qty, new_line.quantity AS new_qty,
       net_delta, invoice_net_delta, invoice_status
FROM invoice_compare('original_lines', 'revised_lines')
ORDER BY line_id;
