-- FOOD-107. Зарплата курьеров
-- BR-10.2, BR-10.3, BR-10.4, BR-10.5, BR-10.6
-- Схема проекта: egorov_food

CREATE OR REPLACE PROCEDURE egorov_food.courier_salary()
LANGUAGE plpgsql
SET search_path = egorov_food
AS $$
DECLARE
    v_month_start date := date_trunc('month', current_date)::date;
    v_next_month date := (date_trunc('month', current_date) + interval '1 month')::date;
    v_year integer := extract(year FROM current_date)::integer;
    v_month integer := extract(month FROM current_date)::integer;

    v_courier record;
    v_coefficient numeric(3,2);
    v_new_coefficient numeric(3,2);
    v_amount numeric(12,2);
BEGIN
    -- Для каждого курьера, нанятого до начала следующего месяца,
    -- считаем только доставленные заказы текущего календарного месяца.
    FOR v_courier IN
        SELECT
            c.courier_id,
            c.coefficient,
            c.status,
            c.dismissal_date,
            COALESCE(d.delivered_count, 0) AS delivered_count,
            COALESCE(d.commission_sum, 0) AS commission_sum
        FROM egorov_food.courier c
        LEFT JOIN (
            SELECT
                o.courier_id,
                count(*) AS delivered_count,
                sum(o.commission) AS commission_sum
            FROM egorov_food."order" o
            WHERE o.status = 'доставлен'
              AND o.order_timestamp >= v_month_start
              AND o.order_timestamp < v_next_month
            GROUP BY o.courier_id
        ) d ON d.courier_id = c.courier_id
        WHERE c.hire_date < v_next_month
    LOOP
        -- При повторном запуске за этот месяц сохраняем коэффициент,
        -- который был применён при первом расчёте.
        SELECT cp.coefficient_used
        INTO v_coefficient
        FROM egorov_food.courier_pay cp
        WHERE cp.courier_id = v_courier.courier_id
          AND cp.year = v_year
          AND cp.month = v_month;

        IF v_coefficient IS NULL THEN
            v_coefficient := v_courier.coefficient;
        END IF;

        -- Зарплата: коэффициент текущего месяца * комиссия доставленных заказов.
        v_amount := round(v_coefficient * v_courier.commission_sum, 2);

        -- Коэффициент на следующий месяц определяется количеством доставок.
        IF v_courier.delivered_count <= 150 THEN
            v_new_coefficient := 0.1;
        ELSIF v_courier.delivered_count <= 250 THEN
            v_new_coefficient := 0.2;
        ELSIF v_courier.delivered_count <= 500 THEN
            v_new_coefficient := 0.3;
        ELSE
            v_new_coefficient := 0.5;
        END IF;

        -- Одна запись на курьера за месяц; при повторном вызове обновляется.
        INSERT INTO egorov_food.courier_pay
            (courier_id, year, month, amount, coefficient_used)
        VALUES
            (v_courier.courier_id, v_year, v_month, v_amount, v_coefficient)
        ON CONFLICT (year, month, courier_id)
        DO UPDATE SET
            amount = EXCLUDED.amount,
            coefficient_used = EXCLUDED.coefficient_used;

        -- Уволенным коэффициент на следующий месяц не назначаем.
        IF v_courier.status <> 'уволен'
           AND (v_courier.dismissal_date IS NULL
                OR v_courier.dismissal_date >= v_next_month)
        THEN
            UPDATE egorov_food.courier
            SET coefficient = v_new_coefficient
            WHERE courier_id = v_courier.courier_id;
        END IF;
    END LOOP;

    RAISE NOTICE 'courier_salary: расчёт выплат за %-% завершён',
        v_year, lpad(v_month::text, 2, '0');
END;
$$;
