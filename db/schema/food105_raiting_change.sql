BEGIN;

SET LOCAL search_path = egorov_food, exts, public;

CREATE OR REPLACE FUNCTION rating_change()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.entity_type = 'блюдо' THEN
            UPDATE product
            SET rating = (
                SELECT ROUND(AVG(r.rating), 2)
                FROM review r
                WHERE r.entity_type = 'блюдо'
                  AND r.entity_id = NEW.entity_id
            )
            WHERE product_id = NEW.entity_id;

        ELSIF NEW.entity_type = 'ресторан' THEN
            UPDATE restaurant
            SET rating = (
                SELECT ROUND(AVG(r.rating), 2)
                FROM review r
                WHERE r.entity_type = 'ресторан'
                  AND r.entity_id = NEW.entity_id
            )
            WHERE restaurant_id = NEW.entity_id;
        END IF;

    ELSIF TG_OP = 'DELETE' THEN
        IF OLD.entity_type = 'блюдо' THEN
            UPDATE product
            SET rating = (
                SELECT ROUND(AVG(r.rating), 2)
                FROM review r
                WHERE r.entity_type = 'блюдо'
                  AND r.entity_id = OLD.entity_id
            )
            WHERE product_id = OLD.entity_id;

        ELSIF OLD.entity_type = 'ресторан' THEN
            UPDATE restaurant
            SET rating = (
                SELECT ROUND(AVG(r.rating), 2)
                FROM review r
                WHERE r.entity_type = 'ресторан'
                  AND r.entity_id = OLD.entity_id
            )
            WHERE restaurant_id = OLD.entity_id;
        END IF;

    ELSIF TG_OP = 'UPDATE' THEN
        -- Если изменился тип отзыва или объект, пересчитываем рейтинг старого объекта.
        IF OLD.entity_type IS DISTINCT FROM NEW.entity_type
           OR OLD.entity_id IS DISTINCT FROM NEW.entity_id
        THEN
            IF OLD.entity_type = 'блюдо' THEN
                UPDATE product
                SET rating = (
                    SELECT ROUND(AVG(r.rating), 2)
                    FROM review r
                    WHERE r.entity_type = 'блюдо'
                      AND r.entity_id = OLD.entity_id
                )
                WHERE product_id = OLD.entity_id;

            ELSIF OLD.entity_type = 'ресторан' THEN
                UPDATE restaurant
                SET rating = (
                    SELECT ROUND(AVG(r.rating), 2)
                    FROM review r
                    WHERE r.entity_type = 'ресторан'
                      AND r.entity_id = OLD.entity_id
                )
                WHERE restaurant_id = OLD.entity_id;
            END IF;
        END IF;

        -- Пересчитываем рейтинг нового объекта.
        IF NEW.entity_type = 'блюдо' THEN
            UPDATE product
            SET rating = (
                SELECT ROUND(AVG(r.rating), 2)
                FROM review r
                WHERE r.entity_type = 'блюдо'
                  AND r.entity_id = NEW.entity_id
            )
            WHERE product_id = NEW.entity_id;

        ELSIF NEW.entity_type = 'ресторан' THEN
            UPDATE restaurant
            SET rating = (
                SELECT ROUND(AVG(r.rating), 2)
                FROM review r
                WHERE r.entity_type = 'ресторан'
                  AND r.entity_id = NEW.entity_id
            )
            WHERE restaurant_id = NEW.entity_id;
        END IF;
    END IF;

    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_rating_change
AFTER INSERT OR DELETE OR UPDATE OF rating, entity_type, entity_id
ON review
FOR EACH ROW
EXECUTE FUNCTION rating_change();

COMMIT;