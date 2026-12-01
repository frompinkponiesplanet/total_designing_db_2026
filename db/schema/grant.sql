/*
    FOOD-109: настройка учётной записи аудитора.
    Скрипт выполняется от имени администратора PostgreSQL.
    Рабочая схема проекта: egorov_food.
*/

-- Проверяем наличие пользователя и создаём его только при отсутствии.
-- Если такая роль уже зарегистрирована, прекращаем выполнение.
DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM pg_catalog.pg_roles
        WHERE rolname = 'inspector'
    ) THEN
        RAISE EXCEPTION
            'Пользователь inspector уже зарегистрирован в PostgreSQL.';
    END IF;

    CREATE ROLE inspector
        LOGIN
        PASSWORD 'NetoSQL2025';
END
$$;


-- Предоставляем аудитору полный набор привилегий
-- на схему и находящиеся в ней объекты.
GRANT ALL PRIVILEGES
ON SCHEMA egorov_food
TO inspector;

GRANT ALL PRIVILEGES
ON ALL TABLES IN SCHEMA egorov_food
TO inspector;

GRANT ALL PRIVILEGES
ON ALL SEQUENCES IN SCHEMA egorov_food
TO inspector;

GRANT ALL PRIVILEGES
ON ALL ROUTINES IN SCHEMA egorov_food
TO inspector;


-- Разрешаем использование схемы exts и выполнение
-- функций расширения uuid-ossp для генерации UUID.
GRANT USAGE
ON SCHEMA exts
TO inspector;

GRANT EXECUTE
ON ALL FUNCTIONS IN SCHEMA exts
TO inspector;


-- Обеспечиваем доступ к системным пространствам имён,
-- необходимым для выполнения запросов и проверки структуры БД.
GRANT USAGE ON SCHEMA information_schema TO inspector;
GRANT USAGE ON SCHEMA pg_catalog TO inspector;


-- Дополнительные права на объекты, которые могут быть созданы
-- в будущем, не устанавливаются.