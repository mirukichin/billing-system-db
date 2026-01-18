/*
СОДЕРЖАНИЕ:
1.  ОЧИСТКА СТАРОЙ СИСТЕМЫ - удаление ранее созданного при его наличии
2.  СОЗДАНИЕ СТРУКТУРЫ - таблицы и связи между ними
3.  ИНДЕКСЫ - для ускорения поиска
4.  ТРИГГЕРЫ - автоматические действия при изменениях
5.  ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ - внутренние функции для работы
6.  ФУНКЦИИ ДЛЯ МЕНЕДЖЕРА (АРМ) - работа с тарифами и абонентами
7.  ФУНКЦИИ ДЛЯ ТЕЛЕФОННОЙ СТАНЦИИ - звонки и списания
8.  ФУНКЦИИ ДЛЯ МОБИЛЬНОГО ПРИЛОЖЕНИЯ - переводы и история
9.  ПРЕДСТАВЛЕНИЯ  - для каждого пользователя
10. РОЛИ И ПРАВА ДОСТУПА - каким из ролей назначены какие права
11. ТЕСТОВЫЕ ДАННЫЕ - примеры для проверки работы
12. СЛУЖЕБНЫЕ ФУНКЦИИ - дополнительные возможности
*/

-- ========================================================
-- 1. ОЧИСТКА СТАРОЙ СИСТЕМЫ
-- ========================================================

-- отзываем привилегии у ролей, если они существуют
DO $$
BEGIN
 -- менеджер (АРМ)
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'manager_arm') THEN

        REVOKE ALL PRIVILEGES ON DATABASE postgres FROM manager_arm;
        
        IF EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'billing') THEN
            REVOKE ALL PRIVILEGES ON SCHEMA billing FROM manager_arm;
            REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA billing FROM manager_arm;
            REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA billing FROM manager_arm;
            REVOKE ALL PRIVILEGES ON ALL FUNCTIONS IN SCHEMA billing FROM manager_arm;
        END IF;
    END IF;
    
    -- телефонная станция
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'telephone_exchange') THEN
        REVOKE ALL PRIVILEGES ON DATABASE postgres FROM telephone_exchange;
        
        IF EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'billing') THEN
            REVOKE ALL PRIVILEGES ON SCHEMA billing FROM telephone_exchange;
            REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA billing FROM telephone_exchange;
            REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA billing FROM telephone_exchange;
            REVOKE ALL PRIVILEGES ON ALL FUNCTIONS IN SCHEMA billing FROM telephone_exchange;
        END IF;
    END IF;
    
    -- мобильное приложение
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'mobile_app') THEN
        REVOKE ALL PRIVILEGES ON DATABASE postgres FROM mobile_app;
        
        IF EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'billing') THEN
            REVOKE ALL PRIVILEGES ON SCHEMA billing FROM mobile_app;
            REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA billing FROM mobile_app;
            REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA billing FROM mobile_app;
            REVOKE ALL PRIVILEGES ON ALL FUNCTIONS IN SCHEMA billing FROM mobile_app;
        END IF;
    END IF;
END
$$;

-- удаление схем и ролей
DROP SCHEMA IF EXISTS billing CASCADE;
DROP ROLE IF EXISTS manager_arm;
DROP ROLE IF EXISTS telephone_exchange;
DROP ROLE IF EXISTS mobile_app;

-- ========================================================
-- 2. СОЗДАНИЕ СТРУКТУРЫ - ТАБЛИЦЫ
-- ========================================================

CREATE SCHEMA billing;

/*
Таблица тарифов:
- Название тарифа (Базовый, Премиум и т.д.)
- Описание - что входит в тариф
- Ежемесячная плата - списания каждый месяц
- Цена минуты - сколько стоит 1 минута разговора
- Активен ли тариф (можно временно отключать)
*/
CREATE TABLE billing.tariffs (
    tariff_id SERIAL PRIMARY KEY,                    -- Уникальный номер тарифа (автоувеличение)
    tariff_name VARCHAR(100) NOT NULL UNIQUE,        -- Название, не может повторяться
    description TEXT,                                -- Подробное описание тарифа
    monthly_fee DECIMAL(10,2) NOT NULL CHECK (monthly_fee >= 0),  -- Абонентская плата
    minute_price DECIMAL(10,2) NOT NULL CHECK (minute_price >= 0),-- Цена минуты разговора
    is_active BOOLEAN DEFAULT TRUE,                  -- Активен ли тариф для подключения
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,  -- Когда создали тариф
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP   -- Когда последний раз меняли
);

/*
Таблица абонентов:
- Номер телефона (уникальный)
- Имя и фамилия
- Какой тариф подключен
- Текущий баланс (может быть отрицательным до -1000)
- Активен ли абонент
*/
CREATE TABLE billing.subscribers (
    subscriber_id SERIAL PRIMARY KEY,                -- Уникальный ID абонента
    phone_number VARCHAR(20) NOT NULL UNIQUE,        -- Номер телефона 
    first_name VARCHAR(100) NOT NULL,                -- Имя
    last_name VARCHAR(100) NOT NULL,                 -- Фамилия
    tariff_id INTEGER REFERENCES billing.tariffs(tariff_id), -- Ссылка на тариф
    balance DECIMAL(10,2) DEFAULT 0.00 CHECK (balance >= -1000.00), -- Баланс
    is_active BOOLEAN DEFAULT TRUE,                  -- Активен ли абонент
    registration_date TIMESTAMP DEFAULT CURRENT_TIMESTAMP, -- Дата регистрации
    last_activity_date TIMESTAMP                      -- Последняя активность (звонок, перевод и т.д.)
);

/*
Таблица операций:
- Кто совершил операцию (ID абонента)
- Тип операции (пополнение, списание, перевод и т.д.)
- Сумма операции
- Для переводов - кому перевели
- Описание операции
*/
CREATE TABLE billing.operations (
    operation_id SERIAL PRIMARY KEY,                 -- Уникальный ID операции
    subscriber_id INTEGER REFERENCES billing.subscribers(subscriber_id), -- Кто совершил
    operation_type VARCHAR(20) CHECK (operation_type IN ('DEPOSIT', 'WITHDRAWAL', 'TRANSFER_OUT', 'TRANSFER_IN', 'MONTHLY_FEE', 'CALL_CHARGE')), -- Тип операции
    amount DECIMAL(10,2) NOT NULL,                   -- Сумма операции
    related_subscriber_id INTEGER REFERENCES billing.subscribers(subscriber_id), -- Для переводов: кто получатель
    description TEXT,                                -- Описание операции
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP   -- Когда операция совершена
);

/*
Таблица звонков:
- Кто звонил
- Кому звонил
- Когда начался звонок
- Сколько длился (в секундах)
- Сколько стоил
- Оплачен ли звонок
*/
CREATE TABLE billing.calls (
    call_id SERIAL PRIMARY KEY,                      -- Уникальный ID звонка
    caller_id INTEGER REFERENCES billing.subscribers(subscriber_id), -- Кто звонил
    recipient_id INTEGER REFERENCES billing.subscribers(subscriber_id), -- Кому звонил
    start_time TIMESTAMP DEFAULT CURRENT_TIMESTAMP,  -- Время начала звонка
    duration_seconds INTEGER CHECK (duration_seconds > 0), -- Длительность в секундах
    cost DECIMAL(10,2),                              -- Стоимость звонка
    is_paid BOOLEAN DEFAULT FALSE                    -- Оплачен ли (станет TRUE после списания)
);

-- ========================================================
-- 3. ИНДЕКСЫ - ДЛЯ БЫСТРОГО ПОИСКА
-- ========================================================

-- Поиск абонента по номеру телефона
CREATE INDEX idx_subscribers_phone ON billing.subscribers(phone_number);

-- Поиск абонентов по тарифу
CREATE INDEX idx_subscribers_tariff ON billing.subscribers(tariff_id);

-- Поиск операций по абоненту (с сортировкой по дате)
CREATE INDEX idx_operations_subscriber ON billing.operations(subscriber_id, created_at DESC);

-- Поиск операций по типу
CREATE INDEX idx_operations_type ON billing.operations(operation_type);

-- Поиск звонков по звонящему
CREATE INDEX idx_calls_caller ON billing.calls(caller_id, start_time DESC);

-- Поиск звонков по принимающему
CREATE INDEX idx_calls_recipient ON billing.calls(recipient_id);

-- ========================================================
-- 4. ТРИГГЕРЫ - АВТОМАТИЧЕСКИЕ ДЕЙСТВИЯ
-- ========================================================

-- Функция для обновления поля updated_at
CREATE OR REPLACE FUNCTION billing.update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;  -- Ставим текущее время
    RETURN NEW;                           -- Возвращаем обновлённую запись
END;
$$ LANGUAGE plpgsql;

-- Создаём триггер: перед обновлением тарифа вызываем функцию выше
CREATE TRIGGER update_tariffs_updated_at
    BEFORE UPDATE ON billing.tariffs      -- Перед обновлением таблицы tariffs
    FOR EACH ROW                          -- Для каждой изменяемой строки
    EXECUTE FUNCTION billing.update_updated_at();  -- Выполнить эту функцию

-- ========================================================
-- 5. ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- ========================================================

-- пользователи не могут воспользоваться ими, они вызываются другими функциями


-- Проверка: достаточно ли денег у абонента
CREATE OR REPLACE FUNCTION billing.check_balance(
    p_subscriber_id INTEGER,  -- ID абонента
    p_amount DECIMAL          -- Сумма для проверки
)
RETURNS BOOLEAN AS $$
DECLARE
    current_balance DECIMAL; 
BEGIN
    SELECT balance INTO current_balance
    FROM billing.subscribers
    WHERE subscriber_id = p_subscriber_id;
    
    RETURN COALESCE(current_balance, 0) >= p_amount;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Обновление баланса и запись операции
CREATE OR REPLACE FUNCTION billing.update_balance(
    p_subscriber_id INTEGER,  -- ID абонента
    p_amount DECIMAL,         -- Сумма (может быть отрицательной для списания)
    p_operation_type VARCHAR  -- Тип операции
)
RETURNS DECIMAL AS $$
DECLARE
    new_balance DECIMAL;
BEGIN
    -- Меняем баланс абонента
    UPDATE billing.subscribers
    SET balance = balance + p_amount,                 -- Увеличиваем/уменьшаем баланс
        last_activity_date = CURRENT_TIMESTAMP        -- Обновляем дату активности
    WHERE subscriber_id = p_subscriber_id
    RETURNING balance INTO new_balance;               -- Запоминаем новый баланс
    
    -- Записываем операцию в историю
    INSERT INTO billing.operations (
        subscriber_id, 
        operation_type, 
        amount, 
        description
    ) VALUES (
        p_subscriber_id,
        p_operation_type,
        p_amount,
        CASE 
            WHEN p_operation_type = 'DEPOSIT' THEN 'Пополнение баланса'
            WHEN p_operation_type = 'WITHDRAWAL' THEN 'Списание средств'
            WHEN p_operation_type = 'MONTHLY_FEE' THEN 'Ежемесячная абонентская плата'
            ELSE 'Прочее списание'
        END
    );
    
    RETURN new_balance;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ========================================================
-- 6. ФУНКЦИИ ДЛЯ МЕНЕДЖЕРА (АРМ)
-- ========================================================

-- Представление тарифов для менеджера (только для просмотра)
CREATE VIEW billing.manager_tariffs_view AS
SELECT 
    tariff_id,
    tariff_name,
    description,
    monthly_fee,
    minute_price,
    is_active,
    created_at,
    updated_at
FROM billing.tariffs
ORDER BY tariff_name;

-- Создание или обновление тарифа
CREATE OR REPLACE FUNCTION billing.manage_tariff(
    p_action VARCHAR,       
    p_tariff_id INTEGER DEFAULT NULL,      -- ID тарифа (для обновления)
    p_tariff_name VARCHAR DEFAULT NULL,    -- Новое название
    p_description TEXT DEFAULT NULL,       -- Новое описание
    p_monthly_fee DECIMAL DEFAULT NULL,    -- Новая абонентская плата
    p_minute_price DECIMAL DEFAULT NULL,   -- Новая цена минуты
    p_is_active BOOLEAN DEFAULT TRUE       -- Активность тарифа
)
RETURNS INTEGER AS $$
DECLARE
    new_id INTEGER;  -- ID созданного или обновлённого тарифа
BEGIN
    IF p_action = 'CREATE' THEN
        -- Создаём новый тариф
        INSERT INTO billing.tariffs (
            tariff_name, 
            description, 
            monthly_fee, 
            minute_price, 
            is_active
        ) VALUES (
            p_tariff_name,
            p_description,
            p_monthly_fee,
            p_minute_price,
            p_is_active
        ) RETURNING tariff_id INTO new_id;  -- Запоминаем ID нового тарифа
        
    ELSIF p_action = 'UPDATE' AND p_tariff_id IS NOT NULL THEN
        -- Обновляем существующий тариф
        UPDATE billing.tariffs
        SET 
            tariff_name = COALESCE(p_tariff_name, tariff_name),       -- Если передано новое имя - меняем, иначе оставляем старое
            description = COALESCE(p_description, description),
            monthly_fee = COALESCE(p_monthly_fee, monthly_fee),
            minute_price = COALESCE(p_minute_price, minute_price),
            is_active = COALESCE(p_is_active, is_active)
        WHERE tariff_id = p_tariff_id
        RETURNING tariff_id INTO new_id;  -- Запоминаем ID обновлённого тарифа
    ELSE
        
        RAISE EXCEPTION 'Invalid action or missing tariff_id';
    END IF;
    
    RETURN new_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Создание нового абонента
CREATE OR REPLACE FUNCTION billing.create_subscriber(
    p_phone_number VARCHAR,    -- Номер телефона
    p_first_name VARCHAR,      -- Имя
    p_last_name VARCHAR,       -- Фамилия
    p_tariff_id INTEGER,       -- ID тарифа
    p_initial_balance DECIMAL DEFAULT 0.00  -- Начальный баланс
)
RETURNS INTEGER AS $$
DECLARE
    new_subscriber_id INTEGER;  -- ID нового абонента
BEGIN
    -- Создаём запись об абоненте
    INSERT INTO billing.subscribers (
        phone_number,
        first_name,
        last_name,
        tariff_id,
        balance
    ) VALUES (
        p_phone_number,
        p_first_name,
        p_last_name,
        p_tariff_id,
        p_initial_balance
    ) RETURNING subscriber_id INTO new_subscriber_id;  -- Запоминаем ID нового абонента
    
    -- Если начальный баланс > 0, добавляем операцию пополнения
    IF p_initial_balance > 0 THEN
        PERFORM billing.update_balance(
            new_subscriber_id,
            p_initial_balance,
            'DEPOSIT'
        );
    END IF;
    
    -- Возвращаем ID нового абонента
    RETURN new_subscriber_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Пополнение баланса абонента
CREATE OR REPLACE FUNCTION billing.deposit_to_balance(
    p_subscriber_id INTEGER,  -- ID абонента
    p_amount DECIMAL          -- Сумма пополнения
)
RETURNS DECIMAL AS $$
BEGIN
    -- Проверяем, что сумма положительная
    IF p_amount <= 0 THEN
        RAISE EXCEPTION 'Amount must be positive';
    END IF;
    
    -- Вызываем внутреннюю функцию обновления баланса
    RETURN billing.update_balance(p_subscriber_id, p_amount, 'DEPOSIT');
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ========================================================
-- 7. ФУНКЦИИ ДЛЯ ТЕЛЕФОННОЙ СТАНЦИИ
-- ========================================================

-- Проверка: сколько минут доступно для разговора
CREATE OR REPLACE FUNCTION billing.get_available_minutes(
    p_subscriber_id INTEGER  
)
RETURNS DECIMAL AS $$
DECLARE
    subscriber_balance DECIMAL;  -- Баланс абонента
    minute_price DECIMAL;        -- Цена минуты по его тарифу
    available_minutes DECIMAL;   -- Сколько минут доступно
BEGIN
    -- Получаем баланс и цену минуты
    SELECT s.balance, t.minute_price
    INTO subscriber_balance, minute_price
    FROM billing.subscribers s
    JOIN billing.tariffs t ON s.tariff_id = t.tariff_id
    WHERE s.subscriber_id = p_subscriber_id
      AND s.is_active = TRUE;  -- Только если абонент активен
    
    -- Если цена минуты 0 (безлимитный тариф) - доступно много минут
    IF minute_price <= 0 THEN
        available_minutes := 999999;
    ELSE
        -- баланс / цена минуты = доступные минуты
        available_minutes := subscriber_balance / minute_price;
    END IF;
    
    RETURN ROUND(GREATEST(available_minutes, 0), 2);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Списание денег за звонок
CREATE OR REPLACE FUNCTION billing.charge_for_call(
    p_caller_id INTEGER,         -- Кто звонил (ID)
    p_recipient_id INTEGER,      -- Кому звонил (ID)
    p_duration_seconds INTEGER   -- Длительность звонка в секундах
)
RETURNS DECIMAL AS $$
DECLARE
    caller_tariff_id INTEGER;    -- Тариф звонящего
    minute_price DECIMAL;        -- Цена минуты у звонящего
    call_cost DECIMAL;           -- Стоимость звонка
    new_balance DECIMAL;         -- Новый баланс после списания
BEGIN
    -- Получаем тариф и цену минуты звонящего
    SELECT s.tariff_id, t.minute_price
    INTO caller_tariff_id, minute_price
    FROM billing.subscribers s
    JOIN billing.tariffs t ON s.tariff_id = t.tariff_id
    WHERE s.subscriber_id = p_caller_id
      AND s.is_active = TRUE;  -- Только если абонент активен
    
    -- (секунды / 60) * цена минуты
    call_cost := (p_duration_seconds / 60.0) * minute_price;
    
    -- Проверяем, достаточно ли денег
    IF NOT billing.check_balance(p_caller_id, call_cost) THEN
        RAISE EXCEPTION 'Insufficient funds for call';
    END IF;

    -- Списываем деньги
    new_balance := billing.update_balance(p_caller_id, -call_cost, 'CALL_CHARGE');
    
    -- Записываем информацию о звонке
    INSERT INTO billing.calls (
        caller_id,
        recipient_id,
        duration_seconds,
        cost,
        is_paid
    ) VALUES (
        p_caller_id,
        p_recipient_id,
        p_duration_seconds,
        call_cost,
        TRUE  -- Помечаем как оплаченный
    );
    
    -- Возвращаем стоимость звонка
    RETURN call_cost;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ========================================================
-- 8. ФУНКЦИИ ДЛЯ МОБИЛЬНОГО ПРИЛОЖЕНИЯ
-- ========================================================

-- Представление операций для абонента
CREATE VIEW billing.subscriber_operations_view AS
SELECT 
    o.operation_id,
    o.subscriber_id,
    o.operation_type,
    o.amount,
    CASE 
        WHEN o.operation_type = 'TRANSFER_OUT' THEN 'Перевод абоненту ' || s2.phone_number
        WHEN o.operation_type = 'TRANSFER_IN' THEN 'Перевод от абонента ' || s2.phone_number
        ELSE o.description
    END as description,
    o.created_at,
    s.phone_number,
    s.balance as current_balance
FROM billing.operations o
JOIN billing.subscribers s ON o.subscriber_id = s.subscriber_id
LEFT JOIN billing.subscribers s2 ON o.related_subscriber_id = s2.subscriber_id  -- Для переводов
WHERE s.is_active = TRUE  -- Только активные абоненты
ORDER BY o.created_at DESC;  -- Сначала новые операции

-- Перевод денег другому абоненту
CREATE OR REPLACE FUNCTION billing.transfer_money(
    p_from_subscriber_id INTEGER,  -- Кто переводит (ID)
    p_to_phone_number VARCHAR,     -- Кому переводит (номер телефона)
    p_amount DECIMAL               -- Сколько переводит
)
RETURNS INTEGER AS $$
DECLARE
    to_subscriber_id INTEGER;      -- ID получателя
    operation_id_out INTEGER;      -- ID операции списания
BEGIN
    -- Проверяем, что сумма положительная
    IF p_amount <= 0 THEN
        RAISE EXCEPTION 'Transfer amount must be positive';
    END IF;
    
    -- Находим получателя по номеру телефона
    SELECT subscriber_id INTO to_subscriber_id
    FROM billing.subscribers
    WHERE phone_number = p_to_phone_number
      AND is_active = TRUE
    LIMIT 1;
    
    -- Если не нашли получателя
    IF to_subscriber_id IS NULL THEN
        RAISE EXCEPTION 'Recipient not found or inactive';
    END IF;
    
    -- Проверяем, что не перевод самому себе
    IF p_from_subscriber_id = to_subscriber_id THEN
        RAISE EXCEPTION 'Cannot transfer to yourself';
    END IF;
    
    -- Проверяем, достаточно ли денег у отправителя
    IF NOT billing.check_balance(p_from_subscriber_id, p_amount) THEN
        RAISE EXCEPTION 'Insufficient funds for transfer';
    END IF;
    
    -- Списание у отправителя
    PERFORM billing.update_balance(p_from_subscriber_id, -p_amount, 'WITHDRAWAL');
    
    -- Зачисление получателю
    PERFORM billing.update_balance(to_subscriber_id, p_amount, 'DEPOSIT');
    
    -- Записываем операцию списания у отправителя
    INSERT INTO billing.operations (
        subscriber_id,
        operation_type,
        amount,
        related_subscriber_id,
        description
    ) VALUES (
        p_from_subscriber_id,
        'TRANSFER_OUT',
        p_amount,
        to_subscriber_id,
        'Перевод другому абоненту'
    ) RETURNING operation_id INTO operation_id_out;  -- Запоминаем ID операции
    
    -- Записываем операцию зачисления у получателя
    INSERT INTO billing.operations (
        subscriber_id,
        operation_type,
        amount,
        related_subscriber_id,
        description
    ) VALUES (
        to_subscriber_id,
        'TRANSFER_IN',
        p_amount,
        p_from_subscriber_id,
        'Перевод от другого абонента'
    );
    
    -- Возвращаем ID операции списания
    RETURN operation_id_out;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Представление информации об абоненте
CREATE VIEW billing.subscriber_info_view AS
SELECT 
    s.subscriber_id,
    s.phone_number,
    s.first_name,
    s.last_name,
    t.tariff_name,
    s.balance,
    billing.get_available_minutes(s.subscriber_id) as available_minutes,  -- Доступные минуты
    s.registration_date  -- Дата регистрации
FROM billing.subscribers s
JOIN billing.tariffs t ON s.tariff_id = t.tariff_id
WHERE s.is_active = TRUE;  -- Только активные абоненты

-- ========================================================
-- 9. СОЗДАНИЕ РОЛЕЙ И НАЗНАЧЕНИЕ ПРАВ
-- ========================================================
/*
Роли:
1. manager_arm - менеджер (АРМ)
2. telephone_exchange - телефонная станция
3. mobile_app - мобильное приложение

ни одна из ролей не имеет прямого доступа к таблицам
*/

-- Роль для менеджера (АРМ)
CREATE ROLE manager_arm WITH LOGIN PASSWORD 'manager_password';

GRANT CONNECT ON DATABASE postgres TO manager_arm;
GRANT USAGE ON SCHEMA billing TO manager_arm;

-- Что может видеть менеджер:
GRANT SELECT ON billing.manager_tariffs_view TO manager_arm;      -- Тарифы
GRANT SELECT ON billing.subscriber_info_view TO manager_arm;      -- Информация об абонентах

-- Какие функции может выполнять менеджер:
GRANT EXECUTE ON FUNCTION billing.manage_tariff TO manager_arm;      -- Управлять тарифами
GRANT EXECUTE ON FUNCTION billing.create_subscriber TO manager_arm;  -- Создавать абонентов
GRANT EXECUTE ON FUNCTION billing.deposit_to_balance TO manager_arm; -- Пополнять баланс

-- Роль для телефонной станции
CREATE ROLE telephone_exchange WITH LOGIN PASSWORD 'exchange_password';

GRANT CONNECT ON DATABASE postgres TO telephone_exchange;
GRANT USAGE ON SCHEMA billing TO telephone_exchange;

-- Какие функции может выполнять телефонная станция:
GRANT EXECUTE ON FUNCTION billing.get_available_minutes TO telephone_exchange;  -- Проверять минуты
GRANT EXECUTE ON FUNCTION billing.charge_for_call TO telephone_exchange;        -- Списывать за звонки

-- Телефонная станция может смотреть таблицу абонентов (только для проверки существования)
GRANT SELECT ON billing.subscribers TO telephone_exchange;

-- Роль для мобильного приложения
CREATE ROLE mobile_app WITH LOGIN PASSWORD 'mobile_password';

GRANT CONNECT ON DATABASE postgres TO mobile_app;
GRANT USAGE ON SCHEMA billing TO mobile_app;

-- Что может видеть мобильное приложение:
GRANT SELECT ON billing.subscriber_operations_view TO mobile_app;  -- Историю операций
GRANT SELECT ON billing.subscriber_info_view TO mobile_app;        -- Информацию о себе

-- Какую функцию может выполнять мобильное приложение:
GRANT EXECUTE ON FUNCTION billing.transfer_money TO mobile_app;    -- Переводить деньги

-- ========================================================
-- 10. ТЕСТОВЫЕ ДАННЫЕ
-- ========================================================

-- Добавляем три тарифа
INSERT INTO billing.tariffs (tariff_name, description, monthly_fee, minute_price) VALUES
('Базовый', 'Базовый тариф', 300.00, 2.50),                  -- 300 руб./мес, 2.5 руб./мин
('Премиум', 'Премиум тариф с безлимитными звонками', 1000.00, 0.00),  -- 1000 руб./мес, 0 руб./мин (безлимит)
('Эконом', 'Экономный тариф', 150.00, 1.50);                 -- 150 руб./мес, 1.5 руб./мин

-- Создаём трёх абонентов
SELECT billing.create_subscriber('+79161234567', 'Иван', 'Иванов', 1, 500.00);   -- Иван на Базовом с 500 руб.
SELECT billing.create_subscriber('+79167654321', 'Петр', 'Петров', 2, 1000.00);  -- Петр на Премиум с 1000 руб.
SELECT billing.create_subscriber('+79169998877', 'Мария', 'Сидорова', 3, 200.00);-- Мария на Эконом с 200 руб.

-- ========================================================
-- 11. СЛУЖЕБНЫЕ ФУНКЦИИ
-- ========================================================

-- Функция для автоматического списания абонентской платы
CREATE OR REPLACE FUNCTION billing.charge_monthly_fees()
RETURNS void AS $$
DECLARE
    subscriber_record RECORD;  -- Переменная для хранения данных об абоненте
BEGIN
    -- Для каждого активного абонента с положительной абонентской платой
    FOR subscriber_record IN 
        SELECT s.subscriber_id, t.monthly_fee
        FROM billing.subscribers s
        JOIN billing.tariffs t ON s.tariff_id = t.tariff_id
        WHERE s.is_active = TRUE
          AND t.monthly_fee > 0  -- Только если тариф имеет абонентскую плату
    LOOP
        -- Списываем абонентскую плату
        PERFORM billing.update_balance(
            subscriber_record.subscriber_id,
            -subscriber_record.monthly_fee,
            'MONTHLY_FEE'
        );
    END LOOP;
END;
$$ LANGUAGE plpgsql;

-- ========================================================
-- 12. СООБЩЕНИЕ ОБ УСПЕШНОМ СОЗДАНИИ
-- ========================================================
DO $$
BEGIN
    RAISE NOTICE 'Биллинг система успешно создана!';
    RAISE NOTICE 'Роли: manager_arm, telephone_exchange, mobile_app';
    RAISE NOTICE 'Схема: billing';
    RAISE NOTICE 'Для использования выполните: psql -U <role_name> -d postgres';
END $$;
