-- Group 5 sample data
-- Adds 10 students, instructors, vehicles, lessons and payments.
-- Each student gets one $75 standard lesson and one $75 payment.
-- The booking and payment calls follow app.py.
-- Staff and vehicle columns follow our physical model.
-- Test this on a separate database first. The full schema still needs checking.
-- Leave ROLLBACK at the bottom for a test run. Use COMMIT to keep the rows.

BEGIN;

CREATE TEMP TABLE group5_seed_customers (customer_id integer PRIMARY KEY)
ON COMMIT DROP;
CREATE TEMP TABLE group5_seed_staff (staff_id integer PRIMARY KEY)
ON COMMIT DROP;
CREATE TEMP TABLE group5_seed_vehicles (vehicle_id integer PRIMARY KEY)
ON COMMIT DROP;

DO $seed$
DECLARE
    i integer;
    new_customer integer;
    new_staff integer;
    new_vehicle integer;
    payment_code varchar(20);
    first_names text[] := ARRAY['Avery','Jordan','Morgan','Riley','Casey','Cameron','Quinn','Parker','Reese','Rowan'];
    last_names text[] := ARRAY['Bennett','Patel','Brooks','Nguyen','Carter','Singh','Reed','Ali','Foster','Kim'];
    instructor_names text[] := ARRAY['Alex','Sam','Taylor','Jamie','Drew','Robin','Jesse','Blair','Devon','Shawn'];
BEGIN
    IF NOT EXISTS (SELECT 1 FROM Ref_Customer_Status
                   WHERE customer_status_code = 'ACTIVE') THEN
        RAISE EXCEPTION 'ACTIVE customer status is missing; check reference data first.';
    END IF;

    SELECT payment_method_code INTO payment_code
    FROM Ref_Payment_Methods
    ORDER BY payment_method_code
    LIMIT 1;
    IF payment_code IS NULL THEN
        RAISE EXCEPTION 'No payment method exists; populate reference data first.';
    END IF;

    IF EXISTS (SELECT 1 FROM Customers
               WHERE email_address LIKE 'group5.seed.%@example.com') THEN
        RAISE EXCEPTION 'Group 5 seed customers already exist; refusing a duplicate run.';
    END IF;

    FOR i IN 1..10 LOOP
        INSERT INTO Staff
            (first_name, last_name, date_of_birth, date_joined_staff,
             other_staff_details)
        VALUES
            (instructor_names[i], 'SeedInstructor' || i,
             DATE '1985-01-01' + i, CURRENT_DATE - 365,
             'Synthetic Group 5 demonstration instructor')
        RETURNING staff_id INTO new_staff;
        INSERT INTO group5_seed_staff VALUES (new_staff);

        INSERT INTO Vehicles (vehicle_details)
        VALUES ('Group5 Seed Vehicle ' || i || ' - automatic training car')
        RETURNING vehicle_id INTO new_vehicle;
        INSERT INTO group5_seed_vehicles VALUES (new_vehicle);

        INSERT INTO Customers
            (first_name, last_name, customer_status_code,
             date_became_customer, date_of_birth, email_address,
             phone_number, amount_outstanding)
        VALUES
            (first_names[i], last_names[i], 'ACTIVE', CURRENT_DATE,
             DATE '2000-01-01' + i,
             'group5.seed.' || i || '@example.com',
             '403-555-' || lpad((100 + i)::text, 4, '0'), 0.00)
        RETURNING customer_id INTO new_customer;
        INSERT INTO group5_seed_customers VALUES (new_customer);

        -- One standard lesson per student, on different days.
        CALL sp_BookLesson(
            new_customer, new_staff, new_vehicle,
            CURRENT_DATE + (i * 2), TIME '10:00', 75.00,
            'Standard City Driving Lesson');

        -- Record the $75 payment using the same call as the app.
        CALL sp_RecordPayment(
            new_customer, payment_code, 75.00,
            'Group5 synthetic payment reference SEED-' || i);
    END LOOP;
END
$seed$;

-- Check the new records and balances below.
SELECT c.customer_id, c.first_name, c.last_name,
       c.amount_outstanding, c.email_address
FROM Customers c
JOIN group5_seed_customers s USING (customer_id)
ORDER BY c.customer_id;

SELECT l.*
FROM Lessons l
JOIN group5_seed_customers s USING (customer_id)
ORDER BY l.customer_id, l.lesson_date, l.lesson_time;

SELECT p.*
FROM Customer_Payments p
JOIN group5_seed_customers s USING (customer_id)
ORDER BY p.customer_id, p.datetime_payment;

-- A $75 lesson minus a $75 payment should leave $0 if the lesson is chargeable.
-- This just checks the balance. It does not update it.
SELECT c.customer_id, c.amount_outstanding AS stored_balance,
       75.00 - COALESCE((SELECT SUM(p.amount_payment)
                         FROM Customer_Payments p
                         WHERE p.customer_id = c.customer_id), 0)
       AS expected_if_lesson_is_chargeable
FROM Customers c
JOIN group5_seed_customers s USING (customer_id)
ORDER BY c.customer_id;

SELECT 'Staff' AS table_name, COUNT(*) AS seeded_rows
FROM Staff WHERE staff_id IN (SELECT staff_id FROM group5_seed_staff)
UNION ALL
SELECT 'Vehicles', COUNT(*) FROM Vehicles
WHERE vehicle_id IN (SELECT vehicle_id FROM group5_seed_vehicles)
UNION ALL
SELECT 'Customers', COUNT(*) FROM Customers
WHERE customer_id IN (SELECT customer_id FROM group5_seed_customers)
UNION ALL
SELECT 'Lessons', COUNT(*) FROM Lessons
WHERE customer_id IN (SELECT customer_id FROM group5_seed_customers)
UNION ALL
SELECT 'Customer_Payments', COUNT(*) FROM Customer_Payments
WHERE customer_id IN (SELECT customer_id FROM group5_seed_customers);

-- Roll back the test run. Change this to COMMIT only if you want to keep it.
-- Generated ID numbers can still advance even when the rows are rolled back.
ROLLBACK;
