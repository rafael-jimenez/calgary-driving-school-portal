-- =========================================================
-- Calgary Driving School Portal - Views, Procedures & Triggers
-- =========================================================

-- 1. VIEWS (6)

CREATE OR REPLACE VIEW vw_activelessons AS
SELECT
    l.lesson_id,
    (c.first_name::text || ' '::text) || c.last_name::text AS customer_name,
    (s.first_name::text || ' '::text) || s.last_name::text AS instructor_name,
    v.vehicle_details,
    l.lesson_date,
    l.lesson_time,
    l.lesson_status_code,
    l.price
FROM lessons l
JOIN customers c ON l.customer_id = c.customer_id
JOIN staff s ON l.staff_id = s.staff_id
JOIN vehicles v ON l.vehicle_id = v.vehicle_id;

CREATE OR REPLACE VIEW vw_customeraccountbalances AS
SELECT
    customer_id,
    (first_name::text || ' '::text) || last_name::text AS customer_name,
    customer_status_code,
    amount_outstanding,
    email_address,
    phone_number
FROM customers;

CREATE OR REPLACE VIEW vw_instructorrevenue AS
SELECT
    s.staff_id,
    (s.first_name::text || ' '::text) || s.last_name::text AS instructor_name,
    COUNT(l.lesson_id) AS total_lessons_taught,
    COALESCE(SUM(l.price), 0.00) AS total_revenue_generated
FROM staff s
LEFT JOIN lessons l
    ON s.staff_id = l.staff_id
   AND l.lesson_status_code::text = 'COMPLETED'::text
GROUP BY s.staff_id, s.first_name, s.last_name;

CREATE OR REPLACE VIEW vw_instructorschedules AS
SELECT
    s.staff_id,
    (s.first_name::text || ' '::text) || s.last_name::text AS instructor_name,
    s.nickname,
    l.lesson_date,
    l.lesson_time,
    l.lesson_status_code
FROM staff s
LEFT JOIN lessons l ON s.staff_id = l.staff_id;

CREATE OR REPLACE VIEW vw_paymenthistory AS
SELECT
    cp.customer_id,
    (c.first_name::text || ' '::text) || c.last_name::text AS customer_name,
    cp.datetime_payment,
    cp.amount_payment,
    pm.payment_method_description
FROM customer_payments cp
JOIN customers c ON cp.customer_id = c.customer_id
JOIN ref_payment_methods pm
    ON cp.payment_method_code::text = pm.payment_method_code::text;

CREATE OR REPLACE VIEW vw_vehicleutilization AS
SELECT
    v.vehicle_id,
    v.vehicle_details,
    COUNT(l.lesson_id) AS total_lessons_booked
FROM vehicles v
LEFT JOIN lessons l ON v.vehicle_id = l.vehicle_id
GROUP BY v.vehicle_id, v.vehicle_details;


-- 2. TRIGGER FUNCTION & TRIGGERS

CREATE OR REPLACE FUNCTION public.fn_sync_customer_balance()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
    IF (TG_TABLE_NAME = 'lessons') THEN
        IF (TG_OP = 'INSERT') THEN
            IF NEW.lesson_status_code <> 'CANCELLED' THEN
                UPDATE Customers
                SET amount_outstanding = amount_outstanding + NEW.price
                WHERE customer_id = NEW.customer_id;
            END IF;
        ELSIF (TG_OP = 'UPDATE') THEN
            IF OLD.lesson_status_code <> 'CANCELLED' THEN
                UPDATE Customers
                SET amount_outstanding = amount_outstanding - OLD.price
                WHERE customer_id = OLD.customer_id;
            END IF;
            IF NEW.lesson_status_code <> 'CANCELLED' THEN
                UPDATE Customers
                SET amount_outstanding = amount_outstanding + NEW.price
                WHERE customer_id = NEW.customer_id;
            END IF;
        ELSIF (TG_OP = 'DELETE') THEN
            IF OLD.lesson_status_code <> 'CANCELLED' THEN
                UPDATE Customers
                SET amount_outstanding = amount_outstanding - OLD.price
                WHERE customer_id = OLD.customer_id;
            END IF;
            RETURN OLD;
        END IF;
    ELSIF (TG_TABLE_NAME = 'customer_payments') THEN
        IF (TG_OP = 'INSERT') THEN
            UPDATE Customers
            SET amount_outstanding = amount_outstanding - NEW.amount_payment
            WHERE customer_id = NEW.customer_id;
        ELSIF (TG_OP = 'DELETE') THEN
            UPDATE Customers
            SET amount_outstanding = amount_outstanding + OLD.amount_payment
            WHERE customer_id = OLD.customer_id;
            RETURN OLD;
        END IF;
    END IF;
    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_lesson_balance_update ON lessons;
CREATE TRIGGER trg_lesson_balance_update
AFTER INSERT OR UPDATE OR DELETE ON lessons
FOR EACH ROW
EXECUTE FUNCTION public.fn_sync_customer_balance();

DROP TRIGGER IF EXISTS trg_payment_balance_update ON customer_payments;
CREATE TRIGGER trg_payment_balance_update
AFTER INSERT OR DELETE ON customer_payments
FOR EACH ROW
EXECUTE FUNCTION public.fn_sync_customer_balance();


-- 3. STORED PROCEDURES (2)

CREATE OR REPLACE PROCEDURE public.sp_booklesson(
    IN p_customer_id integer,
    IN p_staff_id integer,
    IN p_vehicle_id integer,
    IN p_lesson_date date,
    IN p_lesson_time time without time zone,
    IN p_price numeric,
    IN p_details text
)
LANGUAGE plpgsql
AS $procedure$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM Lessons
        WHERE lesson_date = p_lesson_date
          AND lesson_time = p_lesson_time
          AND lesson_status_code <> 'CANCELLED'
          AND (staff_id = p_staff_id OR vehicle_id = p_vehicle_id)
    ) THEN
        RAISE EXCEPTION 'Scheduling conflict: instructor or vehicle is already booked at this date and time.';
    END IF;

    INSERT INTO Lessons (
        customer_id, lesson_status_code, staff_id, vehicle_id,
        lesson_date, lesson_time, price, other_lesson_details
    )
    VALUES (
        p_customer_id, 'SCHEDULED', p_staff_id, p_vehicle_id,
        p_lesson_date, p_lesson_time, p_price, p_details
    );
END;
$procedure$;

CREATE OR REPLACE PROCEDURE public.sp_recordpayment(
    IN p_customer_id integer,
    IN p_payment_method_code character varying,
    IN p_amount_payment numeric,
    IN p_details text
)
LANGUAGE plpgsql
AS $procedure$
BEGIN
    IF p_amount_payment <= 0 THEN
        RAISE EXCEPTION 'Payment amount must be greater than zero.';
    END IF;

    INSERT INTO Customer_Payments (
        customer_id, datetime_payment, payment_method_code,
        amount_payment, other_payment_details
    )
    VALUES (
        p_customer_id, CURRENT_TIMESTAMP, p_payment_method_code,
        p_amount_payment, p_details
    );
END;
$procedure$;
