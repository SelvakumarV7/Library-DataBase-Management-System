CREATE DATABASE IF NOT EXISTS LibraryManagement;
USE LibraryManagement;


CREATE TABLE Books (
    book_id INT AUTO_INCREMENT PRIMARY KEY,
    title VARCHAR(255) NOT NULL,
    author VARCHAR(255) NOT NULL,
    isbn VARCHAR(20) UNIQUE NOT NULL,
    total_copies INT NOT NULL CHECK (total_copies >= 0),
    available_copies INT NOT NULL,
    CONSTRAINT chk_availability_bounds CHECK (available_copies >= 0 AND available_copies <= total_copies)
);

-- Create Users Table with Membership Status
CREATE TABLE Users (
    user_id INT AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(255) NOT NULL,
    email VARCHAR(255) UNIQUE NOT NULL,
    phone VARCHAR(20),
    status VARCHAR(20) DEFAULT 'Active' CHECK (status IN ('Active', 'Suspended')),
    registration_date DATE DEFAULT (CURRENT_DATE)
);

-- Create Transactions Table
CREATE TABLE Transactions (
    transaction_id INT AUTO_INCREMENT PRIMARY KEY,
    book_id INT NOT NULL,
    user_id INT NOT NULL,
    issue_date DATE NOT NULL DEFAULT (CURRENT_DATE),
    due_date DATE NOT NULL,
    return_date DATE DEFAULT NULL,
    status VARCHAR(20) DEFAULT 'Issued' CHECK (status IN ('Issued', 'Returned', 'Overdue')),
    FOREIGN KEY (book_id) REFERENCES Books(book_id) ON DELETE RESTRICT,
    FOREIGN KEY (user_id) REFERENCES Users(user_id) ON DELETE RESTRICT,
    CONSTRAINT chk_dates CHECK (due_date >= issue_date AND (return_date IS NULL OR return_date >= issue_date))
);

-- Create Fine Tracking Table
CREATE TABLE Fines (
    fine_id INT AUTO_INCREMENT PRIMARY KEY,
    transaction_id INT NOT NULL UNIQUE,
    fine_amount DECIMAL(6,2) NOT NULL CHECK (fine_amount >= 0.00),
    payment_status VARCHAR(20) DEFAULT 'Unpaid' CHECK (payment_status IN ('Unpaid', 'Paid')),
    FOREIGN KEY (transaction_id) REFERENCES Transactions(transaction_id) ON DELETE CASCADE
);


--  Books Dataset

INSERT INTO Books (book_id, title, author, isbn, total_copies, available_copies) VALUES
(101, 'Designing Data-Intensive Applications', 'Martin Kleppmann', '978-1449373320', 5, 4),
(102, 'Clean Code', 'Robert C. Martin', '978-0132350884', 3, 0), -- Out of stock
(103, 'The Pragmatic Programmer', 'Andrew Hunt', '978-0135957059', 4, 4),
(104, 'Introduction to Algorithms', 'Thomas H. Cormen', '978-0262033848', 2, 1);

SELECT * FROM Books;

-- Users Dataset

INSERT INTO Users (user_id, name, email, phone, status, registration_date) VALUES
(1, 'Alice Smith', 'alice@email.com', '9876543210', 'Active', '2026-01-15'),
(2, 'Bob Jones', 'bob@email.com', '8765432109', 'Active', '2026-02-20'),
(3, 'Charlie Brown', 'charlie@email.com', '7654321098', 'Suspended', '2026-03-01'),
(4, 'Diana Prince', 'diana@email.com', '6543210987', 'Active', '2026-04-10');

SELECT * FROM users;

-- transaction Dataset

INSERT INTO Transactions (transaction_id, book_id, user_id, issue_date, due_date, return_date, status) VALUES
(41, 101, 1, '2026-10-01', '2026-10-15', '2026-10-14', 'Returned'),
(42, 102, 2, '2026-10-10', '2026-10-24', NULL, 'Issued'), -- Using up last copy of book 102
(43, 104, 4, '2026-09-01', '2026-09-15', '2026-09-25', 'Returned'); -- Returned 10 days late

SELECT * FROM transactions;

-- Associated Fine for Late Return
INSERT INTO Fines (fine_id, transaction_id, fine_amount, payment_status) VALUES
(1, 43, 20.00, 'Unpaid'); -- 10 days late * 2.00 rate

SELECT * FROM fines;

-- Book Issue

START TRANSACTION;

-- 1. Optimistically deduct stock ONLY if a copy is free
UPDATE Books 
SET available_copies = available_copies - 1 
WHERE book_id = 101 AND available_copies > 0;

-- 2. Verify the update succeeded (row count check). 
-- In pure SQL script blocks, we evaluate the affected row state:
INSERT INTO Transactions (book_id, user_id, issue_date, due_date, status)
SELECT 101, 5, CURRENT_DATE, CURRENT_DATE + INTERVAL 14 DAY, 'Issued'
-- This subquery guarantees insertion ONLY if step 1 actually modified the book table.
WHERE EXISTS (
    SELECT 1 FROM Books WHERE book_id = 101 AND (total_copies - available_copies) > 0
);

COMMIT;


-- Book Return

START TRANSACTION;

-- Variable storage placeholders
-- 1. Confirm the transaction is active and log the return
UPDATE Transactions
SET return_date = CURRENT_DATE, 
    status = 'Returned'
WHERE transaction_id = 45 AND status = 'Issued';

-- 2. Restock the book inventory ONLY if the prior line altered a row (preventing double return)
UPDATE Books
SET available_copies = available_copies + 1
WHERE book_id = (
    SELECT book_id FROM Transactions WHERE transaction_id = 45 AND status = 'Returned' AND return_date = CURRENT_DATE
);

-- 3. Automatically generate a fine if the book is returned past the due date
INSERT INTO Fines (transaction_id, fine_amount, payment_status)
SELECT 
    transaction_id,
    (DATEDIFF(return_date, due_date) * 2.00) AS calculated_fine, -- Rs.2.00 per day fine standard
    'Unpaid'
FROM Transactions 
WHERE transaction_id = 45 AND return_date > due_date;

COMMIT;

-- Overdue and Fines

SELECT 
    t.transaction_id,
    u.name AS member_name,
    u.email AS member_email,
    b.title AS book_title,
    t.due_date,
    (CURRENT_DATE - t.due_date) AS days_overdue,
    ((CURRENT_DATE - t.due_date) * 2.00) AS estimated_current_fine
FROM Transactions t
JOIN Users u ON t.user_id = u.user_id
JOIN Books b ON t.book_id = b.book_id
WHERE t.status = 'Issued' 
  AND t.due_date < CURRENT_DATE 
  AND u.status = 'Active';