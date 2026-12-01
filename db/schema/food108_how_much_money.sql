CREATE OR REPLACE VIEW egorov_food.how_much_money AS
WITH RECURSIVE
orders_m AS (
    SELECT
        date_trunc('month', o.order_timestamp)::date AS month_start,
        SUM(o.order_amount) AS sum_no_commission,
        SUM(o.total_amount) AS sum_with_commission
    FROM egorov_food."order" AS o
    WHERE o.status = 'доставлен'
    GROUP BY date_trunc('month', o.order_timestamp)::date
),
months(month_start, last_month) AS (
    SELECT
        MIN(om.month_start),
        MAX(om.month_start)
    FROM orders_m AS om
    HAVING COUNT(*) > 0

    UNION ALL

    SELECT
        (m.month_start + INTERVAL '1 month')::date,
        m.last_month
    FROM months AS m
    WHERE m.month_start < m.last_month
),
pay_m AS (
    SELECT
        make_date(cp.year, cp.month, 1) AS month_start,
        SUM(cp.amount) AS courier_pay
    FROM egorov_food.courier_pay AS cp
    GROUP BY make_date(cp.year, cp.month, 1)
),
monthly AS (
    SELECT
        m.month_start,
        COALESCE(om.sum_no_commission, 0::numeric) AS sum_no_commission,
        COALESCE(om.sum_with_commission, 0::numeric) AS sum_with_commission,
        COALESCE(om.sum_with_commission, 0::numeric)
            - COALESCE(om.sum_no_commission, 0::numeric) AS commission,
        COALESCE(pm.courier_pay, 0::numeric) AS courier_pay
    FROM months AS m
    LEFT JOIN orders_m AS om
        ON om.month_start = m.month_start
    LEFT JOIN pay_m AS pm
        ON pm.month_start = m.month_start
),
monthly_with_previous AS (
    SELECT
        mo.*,
        LAG(mo.commission) OVER (ORDER BY mo.month_start) AS prev_commission
    FROM monthly AS mo
)
SELECT
    TO_CHAR(mwp.month_start, 'YYYY-MM')::text AS year_month,
    mwp.sum_no_commission::numeric AS sum_no_commission,
    mwp.sum_with_commission::numeric AS sum_with_commission,
    mwp.commission::numeric AS commission,
    mwp.prev_commission::numeric AS prev_commission,
    (mwp.commission - mwp.prev_commission)::numeric AS commission_diff,
    mwp.courier_pay::numeric AS courier_pay,
    (mwp.commission - mwp.courier_pay)::numeric AS net_profit
FROM monthly_with_previous AS mwp
ORDER BY mwp.month_start;